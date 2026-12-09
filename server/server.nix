{ config, pkgs, ... }: {
  # System configuration
  time.timeZone = "Europe/Amsterdam";

  # All installed packages
  environment.systemPackages = with pkgs; [
    bat
    byobu
    copyparty-min
    delta
    dig
    docker-compose
    eza
    ffmpeg # for copyparty
    file
    fish
    gcc
    git
    go
    htop
    hugo
    neovim
    optipng
    pstree
    pwgen
    python3
    ripgrep
    sqlite
    syncthing
    tig
    tmux
    unzip
    wget
    zip
  ];
  programs.neovim.enable = true;
  programs.neovim.defaultEditor = true;

  # Security
  services.openssh.settings.PasswordAuthentication = false;
  networking.firewall.allowedTCPPorts = [
    80 443 # web server
    6697   # IRC
    31389  # Minecraft
    8082   # Seafile
    22000  # Syncthing
  ];
  networking.firewall.allowedUDPPorts = [
    24454  # Minecraft voice chat
    22000  # Syncthing
  ];

  # Automatic updates
  system.autoUpgrade = {
    enable = true;
    dates = "04:00";
    randomizedDelaySec = "45min";
    allowReboot = true;
  };

  # Don't waste too much storage (especially due to automatic updates).
  nix.gc = {
    automatic = true;
    dates = "daily";
    options = "--delete-older-than 4d";
  };
  nix.optimise = {
    automatic = true;
    dates = "weekly";
  };
  services.journald.settings.Journal.SystemMaxUse = "400M";

  # User management
  programs.fish.enable = true;
  users.users.maaike = {
    isNormalUser = true;
    home = "/home/maaike";
    shell = pkgs.fish;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [''ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEkqGExf0OKNa+Fzq09JRYQjelMK3CjkqUiQEtrnZAry ayke@elstar-linux'' ];
  };
  users.users.unprivileged = {
    isNormalUser = true;
    home = "/home/unprivileged";
    linger = true;
  };

  # TLS
  users.groups.tlsgroup.members = [ "nginx" "soju"];
  security.acme = {
    acceptTerms = true;
    defaults.email = "acme@aykevl.nl";
    certs."aykevl.nl" = {
      group = "tlsgroup";
      reloadServices = [ "nginx" "soju" ];
      extraDomainNames = [
        "photos.aykevl.nl"
        "ruby.aykevl.nl"
        "www.aykevl.nl"
      ];
    };
  };

  # Postgres
  services.postgresql = {
    enable = true;
  };
  services.postgresqlBackup = {
    enable = true;
    location = "/mnt/storagebox/postgresql-backup";
  };

  # Web service
  services.nginx = {
    enable = true;
    recommendedProxySettings = true;
    virtualHosts."aykevl.nl" = {
      default = true;
      enableACME = true;
      forceSSL = true;
      root = "/srv/aykevl.nl";
      locations."^~ /apps/led-editor/".proxyPass = "http://localhost:8080/";
      locations."/".extraConfig = ''
        try_files /blog/$uri /blog/$uri/index.html $uri $uri/ =404;
      '';
      locations."~ ^/apps/visor/web/".extraConfig = ''
        add_header Cross-Origin-Opener-Policy same-origin;
        add_header Cross-Origin-Embedder-Policy require-corp;
      '';
    };
    virtualHosts."www.aykevl.nl" = {
      enableACME = true;
      forceSSL = true;
      locations."/".return = "301 https://aykevl.nl$request_uri";
    };
  };

  # Hetzner storage box
  users.groups.storagebox = {
    gid = 1000;
    members = [ "maaike" ];
  };
  fileSystems."/mnt/storagebox" = {
    device = "u534655@u534655.your-storagebox.de:/";
    fsType = "fuse.sshfs";
    options = [
      "IdentityFile=/root/keys/storage-box"
      "uid=1000"
      "gid=1000"
      "nodev"
      "noatime"
      "allow_other"
      "default_permissions"
      "reconnect"
    ];
  };

  # Self hosted Google Photos alternative, yay :D
  #services.immich = {
  #  enable = true;
  #  port = 2283;
  #  mediaLocation = "/mnt/storagebox/immich";
  #};
  #services.nginx.virtualHosts."photos.aykevl.nl" = {
  #  enableACME = true;
  #  forceSSL = true;
  #  locations."/".proxyPass = "http://localhost:2283/";
  #  extraConfig = ''
  #    client_max_body_size 50000M;
  #    proxy_read_timeout   600s;
  #    proxy_send_timeout   600s;
  #    send_timeout         600s;
  #  '';
  #};

  # IRC
  services.soju = {
    enable = true;
    adminSocket.enable = true;
    tlsCertificateKey = "/var/lib/acme/aykevl.nl/key.pem";
    tlsCertificate = "/var/lib/acme/aykevl.nl/fullchain.pem";
    hostName = "aykevl.nl";
  };

  # Allow users to run Docker (this should be more secure than running Docker
  # as root).
  virtualisation.docker = {
    enable = false;
    rootless = {
      enable = true;
      setSocketVariable = true;
    };
  };

  # Traccar
  # Also see:
  # https://git.catgirl.cloud/999eagle/dotfiles-nix/-/blob/9953d806b33c2967432e45d1a917aa9021289512/modules/system/server/traccar.nix
  services.traccar = {
    enable = true;
    environmentFile = ./secrets/traccar.env;
    settings = {
      web = {
        url = "https://track.aykevl.nl/";
        address = "127.0.0.1";
        port = "3082";
      };
      protocols.enable = "teltonika,osmand";
      database = {
        driver = "org.postgresql.Driver";
        url = "jdbc:postgresql:traccar";
        user = "traccar";
        password = "$TRACCAR_DB_PASSWORD";
      };
    };
  };
  services.nginx.virtualHosts."track.aykevl.nl" = {
    enableACME = true;
    forceSSL = true;
    locations."/" = {
      proxyPass = "http://localhost:3082";
      recommendedProxySettings = true;
      extraConfig = ''
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;
      '';
    };
  };

  # Minecraft
  # This configuration has mostly been copied from the official Minecraft
  # server in nixpkgs, but used with some modifications to be able to use
  # Fabric instead.
  # Updating Minecraft:
  #  - replace FabricMC JAR file, update name here in systemd config
  #  - update mods (data/mods)
  #  - update VanillaTweaks (data/world/datapacks)
  programs.java.enable = true;
  programs.java.package = pkgs.jdk25;
  users.users.minecraft = {
    isNormalUser = true;
    home = "/home/minecraft";
  };
  systemd.sockets.minecraft_custom = {
    bindsTo = [ "minecraft_custom.service" ];
    socketConfig = {
      ListenFIFO = "/run/minecraft_custom.stdin";
      SocketMode = "0600";
      SocketUser = "minecraft";
      SocketGroup = "users";
      RemoveOnStop = true;
      FlushPending = true;
    };
  };
  systemd.services.minecraft_custom = {
    description = "Minecraft";
    after = [
      "network.target"
      "minecraft_custom.socket"
    ];
    requires = [ "minecraft_custom.socket" ];
    serviceConfig = {
      User = "minecraft";
      Group = "users";
      ExecStart = "/run/current-system/sw/bin/java -Xmx2048M -jar ../fabric-server-mc.26.3-loader.0.19.5-launcher.1.1.2.jar nogui";
      WorkingDirectory = "/home/minecraft/data";
      StandardInput = "socket";
      StandardOutput = "journal";
      StandardError = "journal";

      # Hardening
      CapabilityBoundingSet = [ "" ];
      DeviceAllow = [ "" ];
      LockPersonality = true;
      PrivateDevices = true;
      PrivateTmp = true;
      PrivateUsers = true;
      ProtectClock = true;
      ProtectControlGroups = true;
      #ProtectHome = true; # must be false to be able to access /home/minecraft
      ProtectHostname = true;
      ProtectKernelLogs = true;
      ProtectKernelModules = true;
      ProtectKernelTunables = true;
      ProtectProc = "invisible";
      RestrictAddressFamilies = [
        "AF_INET"
        "AF_INET6"
      ];
      RestrictNamespaces = true;
      RestrictRealtime = true;
      RestrictSUIDSGID = true;
      SystemCallArchitectures = "native";
      UMask = "0077";
    };
    wantedBy = [ "multi-user.target" ];
  };

  # Seafile file syncing
  services.nginx.virtualHosts."files.aykevl.nl" = {
    enableACME = true;
    forceSSL = true;
    locations."/" = {
      proxyPass = "http://localhost:8043";
      recommendedProxySettings = true;
    };
  };

  # Copyparty
  services.nginx.virtualHosts."aykevl.nl".locations."^~ /copyparty/" = {
    proxyPass = "http://localhost:8086/copyparty/";
    extraConfig = ''
      proxy_redirect off;
      # disable buffering (next 3 lines)
      proxy_http_version 1.1;
      proxy_buffering off;
      proxy_request_buffering off;
      # improve download speed from 600 to 1500 MiB/s
      proxy_buffers 32 8k;
      proxy_buffer_size 16k;
      proxy_busy_buffers_size 24k;
      
      proxy_set_header   Connection        "Keep-Alive";
      proxy_set_header   Host              $host;
      proxy_set_header   X-Real-IP         $remote_addr;
      proxy_set_header   X-Forwarded-Proto $scheme;
      proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
    '';
  };

  # Make Syncthing available on the network
  services.nginx.virtualHosts."aykevl.nl".locations."^~ /syncthing/".proxyPass = "http://localhost:8384/";
}

# Manually configured:
# - initial setup (NixOS infect etc)
# - /srv/aykevl.nl webroot (blog etc)
# - /root/keys/storage-box
# - soju account
# - containers:
#   - led-editor-builder
# - Traccar DB setup:
#   $ sudo -u postgres psql
#   postgres=# CREATE USER traccar WITH PASSWORD 'VERYSECRET'; -- change the password first!
#   postgres=# CREATE DATABASE traccar WITH OWNER=traccar;
# - put password in secrets/traccar.env
# - Traccar first account
# - /home/minecraft/data contents
# - Seafile:
#   - `docker-compose up -d` (once)
#   - /mnt/storagebox/seafile-data
#   - /home/maaike/seafile
# - Syncthing:
#   - enable user daemon
#   - connect all other devices
