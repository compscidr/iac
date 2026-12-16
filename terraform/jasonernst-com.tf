resource "digitalocean_vpc" "www-jasonernst-vpc" {
  name     = "www-jasonernst-vpc"
  region   = "sfo2"
  ip_range = "10.10.10.0/24"
}

# size chart: https://developers.digitalocean.com/documentation/changelog/api-v2/new-size-slugs-for-droplet-plan-changes/
# Note: The Terraform resource identifier remains "www-jasonernst-com" for historical reasons
# and because this droplet also serves the main site (www.jasonernst.com). The droplet's
# display name is set to "mail.jasonernst.com" to enable automatic PTR record creation
# by DigitalOcean for mail deliverability.
resource "digitalocean_droplet" "www-jasonernst-com" {
  image    = "ubuntu-24-04-x64"
  name     = "mail.jasonernst.com"
  region   = "sfo2"
  size     = "s-1vcpu-2gb"
  ipv6     = true
  vpc_uuid = digitalocean_vpc.www-jasonernst-vpc.id
  ssh_keys = [digitalocean_ssh_key.github.fingerprint]

  user_data = templatefile("${path.module}/cloud-init/tailscale.yml", {
    tailscale_authkey = data.onepassword_item.tailscale.credential
    hostname          = "www"
  })

  # Deregister from Tailscale before the droplet is destroyed so the
  # replacement node can claim the "www" hostname cleanly. See
  # hermes.tf for rationale (tailscale ssh vs. remote-exec).
  provisioner "local-exec" {
    when       = destroy
    on_failure = continue
    command    = "tailscale ssh root@www -- tailscale logout"
  }

  # Don't let DO provider drift force-replace this droplet. See projects.tf
  # for the full rationale — short version: public_networking regression in
  # provider 2.84.1, user_data comment edits, and image slug default changes
  # should not silently destroy a running host.
  lifecycle {
    ignore_changes = [public_networking, user_data, image]
  }
}

resource "digitalocean_domain" "default" {
  name = "jasonernst.com"
  # Note: Don't use ip_address here - it only sets A record at creation time
  # and won't update if the droplet IP changes. Use explicit records instead.
}

resource "digitalocean_record" "A" {
  domain = digitalocean_domain.default.name
  type   = "A"
  name   = "@"
  value  = digitalocean_droplet.www-jasonernst-com.ipv4_address
}

resource "digitalocean_record" "AAAA" {
  domain = digitalocean_domain.default.name
  type   = "AAAA"
  name   = "@"
  value  = digitalocean_droplet.www-jasonernst-com.ipv6_address
}

resource "digitalocean_record" "CNAME-www" {
  domain = digitalocean_domain.default.name
  type   = "CNAME"
  name   = "www"
  value  = "@"
}

resource "digitalocean_record" "CNAME-staging" {
  domain = digitalocean_domain.default.name
  type   = "CNAME"
  name   = "staging"
  value  = "@"
}

# uptime.jasonernst.com -> uptime-kuma on the www droplet (uptime_kuma role)
resource "digitalocean_record" "CNAME-uptime" {
  domain = digitalocean_domain.default.name
  type   = "CNAME"
  name   = "uptime"
  value  = "@"
}

# ombi.jasonernst.com -> nas (same dynamic IP, managed by dyndns container)
resource "digitalocean_record" "CNAME-ombi" {
  domain = digitalocean_domain.default.name
  type   = "CNAME"
  name   = "ombi"
  value  = "nas.jasonernst.com."
}

# plex.jasonernst.com -> nas (same dynamic IP, managed by dyndns container)
resource "digitalocean_record" "CNAME-plex" {
  domain = digitalocean_domain.default.name
  type   = "CNAME"
  name   = "plex"
  value  = "nas.jasonernst.com."
}

# radarr.jasonernst.com -> nas (same dynamic IP, managed by dyndns container)
resource "digitalocean_record" "CNAME-radarr" {
  domain = digitalocean_domain.default.name
  type   = "CNAME"
  name   = "radarr"
  value  = "nas.jasonernst.com."
}

# sonarr.jasonernst.com -> nas (same dynamic IP, managed by dyndns container)
resource "digitalocean_record" "CNAME-sonarr" {
  domain = digitalocean_domain.default.name
  type   = "CNAME"
  name   = "sonarr"
  value  = "nas.jasonernst.com."
}

# maven.jasonernst.com -> nas (same dynamic IP, managed by dyndns container).
# The Bump CI caching Maven mirror (Reposilite), served through nas' nginx-proxy.
# The container and its VIRTUAL_HOST live in the bump repo (infra/ansible,
# maven_mirror role), not here.
resource "digitalocean_record" "CNAME-maven" {
  domain = digitalocean_domain.default.name
  type   = "CNAME"
  name   = "maven"
  value  = "nas.jasonernst.com."
}

# vpn.jasonernst.com -> nas (same dynamic IP, managed by dyndns container).
# A Bump dev VPN server: the credential service is served through nas' nginx-proxy
# and OpenVPN listens on nas' UDP 1194 (forwarded on the router). The container and
# its VIRTUAL_HOST live in the bump repo (infra/ansible, home_vpn_server role).
resource "digitalocean_record" "CNAME-vpn" {
  domain = digitalocean_domain.default.name
  type   = "CNAME"
  name   = "vpn"
  value  = "nas.jasonernst.com."
}

# The Bump dev VPN server on nas; vpn.jasonernst.com above becomes the prod one.
resource "digitalocean_record" "CNAME-dev-vpn" {
  domain = digitalocean_domain.default.name
  type   = "CNAME"
  name   = "dev.vpn"
  value  = "nas.jasonernst.com."
}

# home.jasonernst.com -> nas (same dynamic IP, managed by dyndns container)
#
# A CNAME rather than a second dyndns container publishing `home` directly: the nas
# already publishes nas.jasonernst.com, that record is load-bearing (media_server's
# VIRTUAL_HOST/LETSENCRYPT_HOST and the four CNAMEs above), and one source of truth
# for the nas' address beats two that can disagree.
#
# `home` previously carried A/AAAA published by beast's dyndns container. Those had
# to be deleted by hand before this CNAME could exist - DNS forbids a CNAME beside
# A/AAAA at the same name - and beast now publishes `beast` instead.
resource "digitalocean_record" "CNAME-home" {
  domain = digitalocean_domain.default.name
  type   = "CNAME"
  name   = "home"
  value  = "nas.jasonernst.com."
}

# projects.jasonernst.com -> projects droplet
resource "digitalocean_record" "A-projects" {
  domain = digitalocean_domain.default.name
  type   = "A"
  name   = "projects"
  value  = digitalocean_droplet.projects.ipv4_address
}

resource "digitalocean_record" "AAAA-projects" {
  domain = digitalocean_domain.default.name
  type   = "AAAA"
  name   = "projects"
  value  = digitalocean_droplet.projects.ipv6_address
}

# hermes.jasonernst.com -> hermes droplet (see hermes.tf). Cosmetic
# for now: the hermes firewall has no public inbound rules.
resource "digitalocean_record" "A-hermes" {
  domain = digitalocean_domain.default.name
  type   = "A"
  name   = "hermes"
  value  = digitalocean_droplet.hermes.ipv4_address
}

resource "digitalocean_record" "AAAA-hermes" {
  domain = digitalocean_domain.default.name
  type   = "AAAA"
  name   = "hermes"
  value  = digitalocean_droplet.hermes.ipv6_address
}

resource "digitalocean_record" "TXT-keybase" {
  domain = digitalocean_domain.default.name
  type   = "TXT"
  name   = "@"
  value  = "keybase-site-verification=YuSsvhu0S_6Oy2jZeTSr9ZojN-hYTcSl4HlWTvYxZBw"
}

# Google site verification
resource "digitalocean_record" "TXT-google" {
  domain = digitalocean_domain.default.name
  type   = "TXT"
  name   = "@"
  value  = "google-site-verification=RoGJzQFlM7_9E-aX1L6ly6A_ztGlKSywHyen151HrBE"
}

# maven verification record
resource "digitalocean_record" "TXT-maven" {
  domain = digitalocean_domain.default.name
  type   = "TXT"
  name   = "@"
  value  = "7mi6gm0pb0"
}

# Firewall - www + mail (consolidated)
resource "digitalocean_firewall" "www" {
  name        = "www-jasonernst-com-fw"
  droplet_ids = [digitalocean_droplet.www-jasonernst-com.id]

  # SSH access via Tailscale only - no public port 22

  # HTTP (ACME/Let's Encrypt challenges)
  inbound_rule {
    protocol         = "tcp"
    port_range       = "80"
    source_addresses = ["0.0.0.0/0", "::/0"]
  }

  # HTTPS
  inbound_rule {
    protocol         = "tcp"
    port_range       = "443"
    source_addresses = ["0.0.0.0/0", "::/0"]
  }

  # SMTP (inbound mail from other servers)
  inbound_rule {
    protocol         = "tcp"
    port_range       = "25"
    source_addresses = ["0.0.0.0/0", "::/0"]
  }

  # SMTPS (implicit TLS submission)
  inbound_rule {
    protocol         = "tcp"
    port_range       = "465"
    source_addresses = ["0.0.0.0/0", "::/0"]
  }

  # IMAPS (implicit TLS)
  inbound_rule {
    protocol         = "tcp"
    port_range       = "993"
    source_addresses = ["0.0.0.0/0", "::/0"]
  }

  # Outbound - allow all (updates, Tailscale, etc.)
  outbound_rule {
    protocol              = "tcp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }

  outbound_rule {
    protocol              = "udp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }

  outbound_rule {
    protocol              = "icmp"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
}

output "droplet_ip_addresses" {
  value = digitalocean_droplet.www-jasonernst-com.ipv4_address
}
