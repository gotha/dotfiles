# dissona.app - record data only; the resource and import blocks that consume
# this live in main.tf. Keys are "<name>/<type>", which is also the
# import id Hetzner expects, so adding a record here is a one-line change.
#
# SOA is deliberately absent: the API owns it and bumps its serial.
locals {
  dissona_app = {
    "@/A"   = { ttl = 60, records = ["64.226.77.137"] }
    "www/A" = { ttl = 60, records = ["64.226.77.137"] }
    # GlitchTip on lucie, which has no public address of its own - this is
    # bastion, which proxies it over the VPN.
    "sentry/A" = { ttl = 60, records = ["64.226.77.137"] }
    # The dev stack in k3s on lucie, reached the same way.
    "dev/A" = { ttl = 60, records = ["64.226.77.137"] }
    # Status pages, also on lucie behind bastion.
    "status/A"     = { ttl = 60, records = ["64.226.77.137"] }
    "status.dev/A" = { ttl = 60, records = ["64.226.77.137"] }
    "@/MX"     = { ttl = 70, records = ["10 mail.hgeorgiev.com."] }
    "@/NS" = {
      ttl = 60
      records = [
        "ns.second-ns.com.",
        "ns1.your-server.de.",
        "ns3.second-ns.de.",
      ]
    }
    "@/TXT" = {
      ttl = 60
      records = [
        "\"v=spf1 mx a ip4:64.226.77.137 ~all\"",
        "\"brevo-code:f045fbd16a71c4b69334fa92a5ea4c57\"",
      ]
    }
    "_dmarc/TXT" = {
      ttl = 60
      records = [
        "\"v=DMARC1; p=quarantine; rua=mailto:postmaster@dissona.app,mailto:rua@dmarc.brevo.com\"",
      ]
    }
    # Brevo signs with its own selectors; bastion keeps mail._domainkey below.
    "brevo1._domainkey/CNAME" = { ttl = 60, records = ["b1.dissona-app.dkim.brevo.com."] }
    "brevo2._domainkey/CNAME" = { ttl = 60, records = ["b2.dissona-app.dkim.brevo.com."] }
    # Brevo click and image tracking; the targets only exist once it verifies.
    "mail/CNAME"     = { ttl = 60, records = ["mail-dissona-app.brand.brevosend.com."] }
    "r.mail/CNAME"   = { ttl = 60, records = ["mail-dissona-app.r.brand.brevosend.com."] }
    "img.mail/CNAME" = { ttl = 60, records = ["mail-dissona-app.img.brand.brevosend.com."] }
    "mail._domainkey/TXT" = {
      ttl = 60
      records = [
        "\"v=DKIM1; k=rsa; \" \"p=MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAv5lL+tQ4RWZe4uzle1iqw2+vNIfpvRV1RIer2f5DkBJgrstV5Y8Gr7qKggfC7Mj21DxauwjhKGe1c0nXIKGRPlaf/Anysl9gPwoiCaGGsKBqqs/xlJzHW5NTJ6qzA6rIblXMjGKNaak43Z1vdIoy3esGe9My0RdNIAQneUp+hn7EhmHwAoe66WZrCfOknyq8/hGa/+/qvasSbdQU8\" \"QXYXmkcGSe5gIyK6wflTQCyEGgM6AtD0toquKfBFKEp5eCCAaWbpQnsron2km68nBInA+d3IH6VFCUQ3GOxzhYfW7O3sVUBqnDKqy1durYbgiib+/Kzz8L3+YElmsHuhg0fRQIDAQAB\"",
      ]
    }
  }
}
