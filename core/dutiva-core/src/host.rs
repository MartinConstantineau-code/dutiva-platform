//! Which network addresses count as the member's own machine or home
//! network. Shared by their own model and Library's own server.

pub(crate) fn private_host(host: &str) -> bool {
    if host == "localhost"
        || host.ends_with(".localhost")
        // An mDNS name (`my-pc.local`); `host` is already lowercase.
        || host.rsplit_once('.').is_some_and(|(_, tld)| tld == "local")
    {
        return true;
    }
    if let Ok(ip) = host.parse::<std::net::Ipv4Addr>() {
        return ip.is_loopback() || ip.is_private() || ip.is_link_local();
    }
    if let Ok(ip) = host.parse::<std::net::Ipv6Addr>() {
        let first = ip.segments()[0];
        return ip.is_loopback() || (first & 0xfe00) == 0xfc00 || (first & 0xffc0) == 0xfe80;
    }
    false
}
