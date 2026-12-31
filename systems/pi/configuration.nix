{
  config,
  pkgs,
  lib,
  ...
}:

let

  # Services exposed via nginx reverse proxy and DNS.
  services = {
    grafana = {
      port = config.services.grafana.settings.server.http_port;
      name = "Grafana";
      description = "Metrics dashboards";
    };
    uptime-kuma = {
      port = config.services.uptime-kuma.settings.PORT;
      name = "Uptime Kuma";
      description = "Service monitoring";
    };
    prometheus = {
      port = config.services.prometheus.port;
      name = "Prometheus";
      description = "Metrics database";
    };
    alertmanager = {
      port = config.services.prometheus.alertmanager.port;
      name = "Alertmanager";
      description = "Alert routing";
    };
    loki = {
      port = 3100;
      name = "Loki";
      description = "Log aggregation";
    };
    jellyfin = {
      port = 8096;
      name = "Jellyfin";
      description = "Media server";
    };
    home-assistant = {
      port = 8123;
      name = "Home Assistant";
      description = "Home automation";
    };
    blocky = {
      port = 4000;
      name = "Blocky";
      description = "DNS ad-blocking";
    };
  };

  cnames = lib.concatStringsSep "\n" (map (name: "${name}  IN  CNAME  @") (lib.attrNames services));

  usbMount = subvol: extraOptions: {
    device = "/dev/disk/by-uuid/1409bcc2-5b89-4d7e-ac96-c1db331053d8";
    fsType = "btrfs";
    options = extraOptions ++ [
      "noauto"
      "nofail"
      "x-systemd.automount"
      "x-systemd.device-timeout=30s"
      "x-systemd.mount-timeout=30s"
      "subvol=${subvol}"
    ];
  };

  grafanaDashboards = lib.mapAttrs' (
    name: value:
    lib.nameValuePair "grafana/dashboards/${name}" {
      source = ./grafana/dashboards/${name};
      group = "grafana";
      user = "grafana";
    }
  ) (builtins.readDir ./grafana/dashboards);

  alertManagerTemplates = lib.mapAttrs' (
    name: value:
    lib.nameValuePair "alertmanager/templates/${name}" {
      source = ./prometheus/alertmanager/templates/${name};
      group = "alertmanager";
      user = "alertmanager";
    }
  ) (builtins.readDir ./prometheus/alertmanager/templates);

  configFiles = {
    "home-assistant/configuration.yaml" = {
      source = ./home-assistant/configuration.yaml;
      group = "home-assistant";
      user = "home-assistant";
      mode = "0644";
    };
    "home-assistant/automations.yaml" = {
      source = ./home-assistant/automations.yaml;
      group = "home-assistant";
      user = "home-assistant";
      mode = "0644";
    };
    "home-assistant/scripts.yaml" = {
      source = ./home-assistant/scripts.yaml;
      group = "home-assistant";
      user = "home-assistant";
      mode = "0644";
    };
    "home-assistant/scenes.yaml" = {
      source = ./home-assistant/scenes.yaml;
      group = "home-assistant";
      user = "home-assistant";
      mode = "0644";
    };
    "alloy/config.alloy" = {
      source = ./loki/config.alloy;
      group = "alloy";
      user = "alloy";
      mode = "0644";
    };
  };

in
{
  imports = [ ./github-runners ];

  hardware.enableRedistributableFirmware = true;

  # Keep low-space GC for builds and prune old generations less frequently.
  nix.settings = {
    min-free = 2 * 1024 * 1024 * 1024;
    max-free = 8 * 1024 * 1024 * 1024;
  };
  nix.gc.options = lib.mkForce "--delete-older-than 14d";
  nix.gc.dates = "Sun *-*-01..07 03:15:00";

  boot = {
    supportedFilesystems.zfs = lib.mkForce false;
    initrd.availableKernelModules = [
      "xhci_pci"
      "usbhid"
      "usb_storage"
    ];
    loader = {
      grub.enable = false;
      generic-extlinux-compatible.enable = true;
    };
    tmp = {
      cleanOnBoot = true;
      useTmpfs = true;
      tmpfsSize = "2G";
    };
  };

  fileSystems = {
    "/" = {
      device = "/dev/disk/by-label/NIXOS_SD";
      fsType = "ext4";
      options = [ "noatime" ];
    };

    "/var/lib/prometheus2/data" = {
      fsType = "tmpfs";
      options = [ "size=2G" ];
    };

    "/var/cache/jellyfin" = {
      fsType = "tmpfs";
      options = [ "size=3G" ];
    };

    "/mnt/datasets" = usbMount "datasets" [ "compress=zstd" ];
    "/mnt/media" = usbMount "media" [ ];
    "/mnt/cache" = usbMount "cache" [ "noatime" ];
  };

  environment.etc = configFiles // grafanaDashboards // alertManagerTemplates;

  networking = {
    hostName = "pi";

    wireless = {
      enable = true;
      interfaces = [ "wlan0" ];
      allowAuxiliaryImperativeNetworks = true;
    };

    networkmanager.enable = false;

    defaultGateway = {
      address = "192.168.0.1";
      interface = "wlan0";
    };

    interfaces."wlan0" = {
      ipv4.addresses = [
        {
          address = "192.168.0.2";
          prefixLength = 24;
        }
      ];
    };

    firewall = {
      allowedTCPPorts = [
        80 # HTTP
        443 # HTTPS
        53 # DNS
      ];
      allowedUDPPorts = [
        53 # DNS
        67 # DHCP server
        68 # DHCP client
        5353 # mDNS
        2049 # NFS
      ];
    };
  };

  services.fail2ban = {
    enable = true;
    # The built-in jail follows openssh.ports. A second jail without a port
    # setting inherits all TCP ports and blocks DNS, dashboards and logs too.
    jails.sshd.settings = {
      findtime = 600;
      bantime = 3600;
    };
  };

  users.users = {
    pi = {
      isNormalUser = true;
      extraGroups = [ "wheel" ];
      openssh.authorizedKeys.keyFiles = [
        ../mba/carl.pub
        ../t1/carl.pub
      ];
      openssh.authorizedKeys.keys = [
        # Carl's MacBook Air (carls-macbook-air on the tailnet).
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICj6rO7yzN3+uK48a2N+6TPQlwvk3Qfw85Mffom3ebyc"
      ];
    };
  };

  services.avahi = {
    enable = true;
    nssmdns4 = true;
    publish = {
      enable = true;
      addresses = true;
    };
  };

  # The tailnet gets the same firewall as the LAN, so services stay behind nginx.
  services.tailscale = {
    useRoutingFeatures = "server";
    extraSetFlags = [
      "--advertise-routes=192.168.0.0/24"
      "--advertise-exit-node"
    ];
  };

  # Keep the upload spool in the daemon's existing tmpfs RuntimeDirectory.
  systemd.services.tailscaled.environment.TS_LOGS_DIR = "/run/tailscale";

  services.journald.storage = "volatile";

  services.restic.backups.datasets = {
    repository = "rclone:gdrive:/Datasets";
    paths = [ "/mnt/datasets" ];
    extraBackupArgs = [ "--read-concurrency=1" ];

    # TODO Populate secrets automatically.
    passwordFile = "/etc/nixos/secrets/restic/datasets";
    rcloneConfigFile = "/etc/nixos/secrets/restic/rclone.conf";
    rcloneOptions = {
      tpslimit = "0.5";
      tpslimit-burst = "1";
    };
    timerConfig = {
      OnCalendar = "Mon *-*-* 00:00:00";
      Persistent = true;
    };
  };

  # Automatically backup media to Google Drive.
  services.restic.backups.media = {
    repository = "rclone:gdrive:/Media";
    paths = [ "/mnt/media" ];
    extraBackupArgs = [ "--read-concurrency=1" ];

    # TODO Populate secrets automatically.
    passwordFile = "/etc/nixos/secrets/restic/media";
    rcloneConfigFile = "/etc/nixos/secrets/restic/rclone.conf";
    rcloneOptions = {
      tpslimit = "0.5";
      tpslimit-burst = "1";
    };
    timerConfig = {
      OnCalendar = "Tue *-*-* 00:00:00";
      Persistent = true;
    };
  };

  # Backup indexes are regenerable; keep them off the SD card as well.
  systemd.services.restic-backups-datasets = {
    unitConfig = {
      RequiresMountsFor = [ "/mnt/cache" ];
      StartLimitIntervalSec = "1d";
      StartLimitBurst = 5;
    };
    environment.RESTIC_CACHE_DIR = lib.mkForce "/mnt/cache/restic/datasets";
    environment.GOMAXPROCS = "1";
    serviceConfig = {
      Restart = "on-failure";
      RestartSec = "15min";
      Nice = 19;
      IOSchedulingClass = "idle";
      MemoryHigh = "768M";
      MemoryMax = "1G";
      MemorySwapMax = 0;
    };
  };
  systemd.services.restic-backups-media = {
    unitConfig = {
      RequiresMountsFor = [ "/mnt/cache" ];
      StartLimitIntervalSec = "1d";
      StartLimitBurst = 5;
    };
    environment.RESTIC_CACHE_DIR = lib.mkForce "/mnt/cache/restic/media";
    environment.GOMAXPROCS = "1";
    serviceConfig = {
      Restart = "on-failure";
      RestartSec = "15min";
      Nice = 19;
      IOSchedulingClass = "idle";
      MemoryHigh = "768M";
      MemoryMax = "1G";
      MemorySwapMax = 0;
    };
  };

  services.btrfs.autoScrub = {
    enable = true;
    interval = "monthly";
    fileSystems = [
      "/mnt/media"
    ];
  };

  services.jellyfin = {
    enable = true;
  };

  services.dnsmasq = {
    enable = true;
    settings = {
      dhcp-range = "192.168.0.3,192.168.0.99,24h";
      dhcp-option = [
        "option:router,192.168.0.1"
        "option:dns-server,192.168.0.2"
      ];
      domain = "home.local";
      dhcp-authoritative = true;
      dhcp-lease-max = 100;
      log-dhcp = true;
      port = 0; # Disables DNS service since Blocky will handle it
    };
  };

  systemd.services.blocky-zone = {
    before = [ "blocky.service" ];
    requiredBy = [ "blocky.service" ];
    after = [
      "tailscaled.service"
      "network-online.target"
    ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      Restart = "on-failure";
      RestartSec = "10s";
    };
    path = [ pkgs.tailscale ];
    script = ''
      for i in {1..30}; do
        ip=$(tailscale ip -4 2>/dev/null) && [[ $ip =~ ^100\. ]] && break
        sleep 3
      done
      [[ $ip =~ ^100\. ]] || exit 1
      mkdir -p /var/lib/blocky
      printf "@  IN  A  192.168.0.2\n@  IN  A  $ip\n" > /var/lib/blocky/zone
    '';
  };

  services.blocky = {
    enable = true;
    enableConfigCheck = false;
    settings = {
      ports.dns = 53;
      ports.http = 4000;
      prometheus.enable = true;
      queryLog.type = "none";
      caching = {
        minTime = "5m";
        maxTime = "30m";
        prefetching = true;
      };
      upstreams.groups.default = [
        "https://1.1.1.1/dns-query"
        "https://1.0.0.1/dns-query"
      ];
      bootstrapDns = {
        upstream = "https://one.one.one.one/dns-query";
        ips = [
          "1.1.1.1"
          "1.0.0.1"
        ];
      };
      blocking = {
        blackLists = {
          ads = [
            "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts"
            "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/wildcard/multi.txt"
            "https://big.oisd.nl/domainswild"
            "https://adguardteam.github.io/AdGuardSDNSFilter/Filters/filter.txt"
            "https://pgl.yoyo.org/adservers/serverlist.php?hostformat=hosts&showintro=0&mimetype=plaintext"
            "https://urlhaus.abuse.ch/downloads/hostfile/"
          ];
        };
        clientGroupsBlock = {
          default = [ "ads" ];
        };
      };

      conditional = {
        mapping = {
          "ts.net" = "100.100.100.100";
        };
      };

      customDNS = {
        customTTL = "1h";
        filterUnmappedTypes = true;
        zone = lib.concatStringsSep "\n" [
          "$ORIGIN home."
          "$TTL 86400"
          "$INCLUDE /var/lib/blocky/zone"
          "www  IN  CNAME  @"
          "${config.networking.hostName}  IN  CNAME  @"
          cnames
        ];
      };
    };
  };

  services.loki = {
    enable = true;
    configFile = ./loki/config.yml;
  };

  services.alloy = {
    enable = true;
    extraFlags = [
      "--disable-reporting"
    ];
  };

  services.grafana = {
    enable = true;
    settings = {
      server = {
        http_addr = "127.0.0.1";
        http_port = 3000;
        domain = "localhost";
      };
      panels.disable_sanitize_html = true;
      analytics.reporting_enabled = false;
      security.secret_key = "$__file{/etc/nixos/secrets/grafana}";
    };
    declarativePlugins = with pkgs.grafanaPlugins; [
      grafana-piechart-panel
    ];
    provision.enable = true;
    provision.datasources.settings.datasources = [
      {
        name = "Prometheus";
        type = "prometheus";
        access = "proxy";
        url = "http://127.0.0.1:${toString config.services.prometheus.port}";
        isDefault = true;
        uid = "prometheus";
      }
      {
        name = "Loki";
        type = "loki";
        access = "proxy";
        url = "http://127.0.0.1:${toString services.loki.port}";
        uid = "loki";
      }
    ];
    provision.dashboards.settings.providers = [
      {
        name = "My Dashboards";
        options.path = "/etc/grafana/dashboards";
      }
    ];
  };

  services.prometheus = {
    enable = true;
    listenAddress = "127.0.0.1";
    webExternalUrl = "https://prometheus.home";
    globalConfig = {
      scrape_interval = "15s";
      scrape_timeout = "10s";
      evaluation_interval = "15s";
    };
    scrapeConfigs = [
      {
        job_name = "node_exporter";
        static_configs = [
          {
            targets = [ "localhost:${toString config.services.prometheus.exporters.node.port}" ];
            labels.instance = config.networking.hostName;
          }
          {
            targets = [ "pi-zero.local:9100" ];
            labels.instance = "pi-zero";
          }
          {
            targets = [ "t1:9100" ];
            labels.instance = "t1";
          }
          {
            targets = [ "mba:9100" ];
            labels.instance = "mba";
          }
        ];
      }

      {
        job_name = "blocky";
        static_configs = [
          {
            targets = [ "127.0.0.1:${toString services.blocky.port}" ];
            labels.instance = config.networking.hostName;
          }
        ];
      }
    ];
    ruleFiles = [ ./prometheus/rules.yml ];
    alertmanagers = [
      {
        scheme = "http";
        path_prefix = "";
        static_configs = [
          {
            targets = [
              "127.0.0.1:${toString config.services.prometheus.alertmanager.port}"
            ];
          }
        ];
      }
    ];

    exporters = {
      node = {
        enable = true;
        listenAddress = "127.0.0.1";
        enabledCollectors = [
          "systemd"
          "textfile"
        ];
        extraFlags = [
          "--collector.textfile.directory=/run/prometheus-node-exporter/textfile-collector"
        ];
      };
      systemd = {
        enable = true;
        listenAddress = "127.0.0.1";
      };

    };

    alertmanager = {
      enable = true;
      listenAddress = "127.0.0.1";
      webExternalUrl = "https://alertmanager.home";
      configText = builtins.readFile ./prometheus/alertmanager/config.yml;
      environmentFile = "/etc/nixos/secrets/alertmanager.env";
      checkConfig = false;
    };
  };

  # Enable IO accounting per service so cgroup stats are available.
  systemd.settings.Manager.DefaultIOAccounting = true;

  systemd.tmpfiles.rules = [
    "d /mnt/cache/restic/datasets 0700 root root -"
    "d /mnt/cache/restic/media 0700 root root -"
    "d /run/prometheus-node-exporter/textfile-collector 0755 root root -"
  ];

  # Collect per-service IO stats from systemd cgroups and expose via node_exporter textfile.
  systemd.services.prometheus-systemd-io = {
    description = "Collect per-service I/O stats for Prometheus";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = pkgs.writeShellScript "collect-systemd-io" ''
        set -euo pipefail
        outdir=/run/prometheus-node-exporter/textfile-collector
        tmp=$(mktemp "$outdir/systemd-io.XXXXXX")
        trap 'rm -f "$tmp"' EXIT
        {
          echo "# HELP systemd_unit_io_bytes_total Cumulative bytes read or written by a systemd service."
          echo "# TYPE systemd_unit_io_bytes_total counter"
          for unit in $(${pkgs.systemd}/bin/systemctl list-units --type=service --state=running --no-legend --plain | ${pkgs.gawk}/bin/awk '{print $1}'); do
            read_bytes=$(${pkgs.systemd}/bin/systemctl show "$unit" -p IOReadBytes --value 2>/dev/null)
            write_bytes=$(${pkgs.systemd}/bin/systemctl show "$unit" -p IOWriteBytes --value 2>/dev/null)
            [[ "$read_bytes" =~ ^[0-9]+$ ]] && printf 'systemd_unit_io_bytes_total{unit="%s",direction="read"} %s\n' "$unit" "$read_bytes"
            [[ "$write_bytes" =~ ^[0-9]+$ ]] && printf 'systemd_unit_io_bytes_total{unit="%s",direction="write"} %s\n' "$unit" "$write_bytes"
          done
        } > "$tmp"
        chmod 644 "$tmp"
        mv "$tmp" "$outdir/systemd-io.prom"
      '';
    };
  };

  systemd.timers.prometheus-systemd-io = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "30s";
      OnUnitActiveSec = "30s";
    };
  };

  virtualisation.oci-containers.backend = "podman";
  virtualisation.oci-containers.containers.home-assistant = {
    image = "ghcr.io/home-assistant/home-assistant:2024.12.1";
    volumes = [
      "/etc/home-assistant:/config"
      "/etc/localtime:/etc/localtime:ro"
      "/run/dbus:/run/dbus:ro"
    ];
    extraOptions = [
      "--network=host"
      "--privileged"
    ];
  };

  services.nfs.server = {
    enable = true;
    exports = ''
      /mnt/datasets t1.local(rw,sync,no_subtree_check,sec=sys,root_squash)
      /mnt/media t1.local(rw,sync,no_subtree_check,sec=sys,root_squash)
    '';
  };

  security.sudo.wheelNeedsPassword = false;

  security.acme = {
    defaults.email = "c@rlth.me";
    acceptTerms = true;
  };

  systemd.services.nginx-self-signed = {
    description = "Generate self-signed certificates for nginx";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      StateDirectory = "nginx";
      User = "nginx";
      Group = "nginx";
    };
    script = ''
      if [ ! -f "$STATE_DIRECTORY/self-signed.key" ]; then
        ${pkgs.openssl}/bin/openssl req -x509 -nodes -days 365 -newkey rsa:4096 \
          -keyout "$STATE_DIRECTORY/self-signed.key" \
          -out "$STATE_DIRECTORY/self-signed.crt" \
          -subj "/CN=*.home/O=Home Lab/C=SE"
        chmod 400 "$STATE_DIRECTORY/self-signed.key"
        chmod 444 "$STATE_DIRECTORY/self-signed.crt"
      fi
    '';
  };

  services.uptime-kuma = {
    enable = true;
    settings = {
      PORT = "8080";
    };
  };

  services.nginx =
    let
      mkServiceCard = subdomain: svc: ''
        <a href="https://${subdomain}.home" class="service-card">
          <h2>${svc.name}</h2>
          <p>${svc.description}</p>
          <div class="url">${subdomain}.home</div>
        </a>
      '';

      html =
        builtins.replaceStrings
          [ "{{SERVICES}}" ]
          [ (lib.concatStringsSep "\n" (lib.mapAttrsToList mkServiceCard services)) ]
          (builtins.readFile ./www/index.html);

      index = pkgs.writeTextDir "index.html" html;

      sslConfig = {
        addSSL = true;
        enableACME = false;
        sslCertificate = "/var/lib/nginx/self-signed.crt";
        sslCertificateKey = "/var/lib/nginx/self-signed.key";
        extraConfig = ''
          ssl_stapling off;
          ssl_stapling_verify off;
        '';
      };

      mkVirtualHost =
        subdomain: svc:
        sslConfig
        // {
          basicAuthFile = "/etc/nixos/secrets/nginx-htpasswd";
          locations."/" = {
            proxyPass = "http://127.0.0.1:${toString svc.port}";
            proxyWebsockets = true;
          };
        };

      virtualHosts = lib.mapAttrs' (
        subdomain: svc: lib.nameValuePair "${subdomain}.home" (mkVirtualHost subdomain svc)
      ) services;

      wwwConfig = sslConfig // {
        root = index;
        locations."/" = {
          index = "index.html";
          tryFiles = "$uri $uri/ /index.html";
        };
      };
    in
    {
      enable = true;
      recommendedProxySettings = true;
      recommendedOptimisation = true;
      recommendedGzipSettings = true;
      recommendedTlsSettings = true;

      virtualHosts = virtualHosts // {
        "www.home" = wwwConfig;
        "${config.networking.hostName}.home" = wwwConfig;
        "${config.networking.hostName}.local" = wwwConfig // {
          default = true;
        };
      };
    };

  # Push heartbeat every 5 minutes.
  systemd.services.heartbeat = {
    description = "Send heartbeat";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      EnvironmentFile = "/etc/nixos/secrets/heartbeat.env";
    };
    script = ''
      set -euo pipefail
      : "''${HEARTBEAT_URL:?missing}"
      : "''${HEARTBEAT_SECRET:?missing}"
      ${pkgs.curl}/bin/curl -sf -X POST -H "X-Heartbeat-Secret: $HEARTBEAT_SECRET" "$HEARTBEAT_URL"
    '';
  };

  systemd.timers.heartbeat = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*:0/5";
      Persistent = true;
    };
  };

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "23.11"; # Did you read the comment?
}
