//! Addresses and sites. A site is the registrable domain, such as `tokopedia.com`, because pages of one
//! owner share a login. Anything that is not https is a site of its own.

use std::net::{IpAddr, Ipv4Addr, Ipv6Addr};
use url::{Host, Url};

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum BadAddress {
    Unreadable,
    /// `file:`, `javascript:`, `data:`, the browser's own pages and so on.
    NotAWebPage,
    /// `https://bank.com@evil.com` exists to mislead.
    HasLogin,
}

/// Reads an address that an AI or a page gave. Only normal web pages pass.
pub fn web_address(text: &str) -> Result<Url, BadAddress> {
    let text = text.trim();
    let with_scheme;
    let looks_bare = !text.contains("://")
        && text.split(['/', '?', '#']).next().is_some_and(|h| h.contains('.') && !h.contains(' '))
        && !["javascript:", "data:", "mailto:", "file:", "blob:", "about:"].iter().any(|s| text.to_ascii_lowercase().starts_with(s));
    let url = if looks_bare {
        with_scheme = format!("https://{text}");
        Url::parse(&with_scheme)
    } else {
        Url::parse(text)
    }
    .map_err(|_| BadAddress::Unreadable)?;
    if !matches!(url.scheme(), "http" | "https") || url.host().is_none() {
        return Err(BadAddress::NotAWebPage);
    }
    if !url.username().is_empty() || url.password().is_some() {
        return Err(BadAddress::HasLogin);
    }
    Ok(url)
}

/// The site an address belongs to, as text that people can read in a question.
pub fn site_of(url: &Url) -> String {
    let host = match url.host() {
        Some(Host::Domain(name)) => {
            let name = name.trim_end_matches('.').to_ascii_lowercase();
            psl::domain_str(&name).map(str::to_owned).unwrap_or(name)
        }
        Some(host) => host.to_string(),
        None => return url.scheme().to_owned(),
    };
    let port = url.port().map(|p| format!(":{p}")).unwrap_or_default();
    if url.scheme() == "https" { format!("{host}{port}") } else { format!("{}://{host}{port}", url.scheme()) }
}

/// Extensions, among them the ones that keep passwords, and the browser's own pages are only for the person.
pub fn is_for_ai(url: &str) -> bool {
    let mut url = url.trim().to_ascii_lowercase();
    // These carry the address of the page they came from.
    while let Some(inner) = ["blob:", "filesystem:", "view-source:"].iter().find_map(|w| url.strip_prefix(w)).map(str::to_owned) {
        url = inner;
    }
    let scheme = url.split(':').next().unwrap_or_default();
    !(scheme.ends_with("extension") || scheme.starts_with("chrome") || scheme == "devtools")
}

pub fn site_of_text(url: &str) -> Option<String> {
    Url::parse(url).ok().filter(|u| u.host().is_some()).map(|u| site_of(&u))
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Place {
    ThisComputer,
    HomeNetwork,
    Internet,
}

/// Where an address leads. Names without a dot and `.local` names only exist on the own network.
pub fn place_of(url: &Url) -> Place {
    match url.host() {
        Some(Host::Ipv4(ip)) => place_of_ip(IpAddr::V4(ip)),
        Some(Host::Ipv6(ip)) => place_of_ip(IpAddr::V6(ip)),
        Some(Host::Domain(name)) => {
            let name = name.trim_end_matches('.').to_ascii_lowercase();
            if name == "localhost" || name.ends_with(".localhost") {
                Place::ThisComputer
            } else if !name.contains('.') || name.ends_with(".local") || name.ends_with(".home.arpa") || name.ends_with(".internal") {
                Place::HomeNetwork
            } else {
                Place::Internet
            }
        }
        None => Place::Internet,
    }
}

fn place_of_ip(ip: IpAddr) -> Place {
    match ip {
        IpAddr::V4(ip) => place_of_v4(ip),
        IpAddr::V6(ip) => {
            if let Some(v4) = ip.to_ipv4_mapped() {
                return place_of_v4(v4);
            }
            let first = ip.segments()[0];
            if ip == Ipv6Addr::LOCALHOST || ip.is_unspecified() {
                Place::ThisComputer
            } else if first & 0xfe00 == 0xfc00 || first & 0xffc0 == 0xfe80 {
                Place::HomeNetwork
            } else {
                Place::Internet
            }
        }
    }
}

fn place_of_v4(ip: Ipv4Addr) -> Place {
    if ip.is_loopback() || ip.is_unspecified() {
        Place::ThisComputer
    } else if ip.is_private() || ip.is_link_local() {
        Place::HomeNetwork
    } else {
        Place::Internet
    }
}

/// Sites a person named in a message, such as "compare shopee.co.id and https://tokopedia.com/laptop".
pub fn sites_in(text: &str) -> Vec<String> {
    let mut found = Vec::new();
    for word in text.split_whitespace() {
        let word = word.trim_matches(|c: char| !c.is_alphanumeric() && c != '/' && c != ':');
        // An e-mail address names a person, not a site to visit.
        if word.contains('@') {
            continue;
        }
        let Ok(url) = web_address(word) else { continue };
        let real = match url.host() {
            Some(Host::Domain(name)) => word.contains("://") || psl::suffix(name.as_bytes()).is_some_and(|s| s.is_known()) && psl::domain_str(name).is_some(),
            Some(_) => word.contains("://"),
            None => false,
        };
        let site = site_of(&url);
        if real && !found.contains(&site) {
            found.push(site);
        }
    }
    found
}

/// Whether an address is on one of these sites, as a person wrote them: "example.com" also stands for
/// "mail.example.com", and never for "badexample.com" or "example.com.bad.net".
pub fn is_on(url: &str, sites: &[String]) -> bool {
    let Ok(url) = web_address(url) else { return false };
    let Some(host) = url.host_str().map(|h| h.trim_end_matches('.').to_ascii_lowercase()) else { return false };
    sites.iter().any(|site| {
        let site = site.trim().to_ascii_lowercase();
        let (name, port) = match site.rsplit_once(':') {
            Some((name, port)) if !port.is_empty() && port.bytes().all(|b| b.is_ascii_digit()) => (name, Some(port)),
            _ => (site.as_str(), None),
        };
        !name.is_empty()
            && (host == name || host.strip_suffix(name).is_some_and(|rest| rest.ends_with('.')))
            && port.is_none_or(|p| url.port_or_known_default().map(|p| p.to_string()).as_deref() == Some(p))
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn site(s: &str) -> String {
        site_of(&Url::parse(s).unwrap())
    }

    #[test]
    fn pages_of_one_owner_are_one_site() {
        assert_eq!(site("https://mail.google.com/a"), "google.com");
        assert_eq!(site("https://www.bbc.co.uk/"), "bbc.co.uk");
        // Two people on the same host service are two sites.
        assert_ne!(site("https://alice.github.io"), site("https://mallory.github.io"));
        assert_ne!(site("https://bank.com"), site("http://bank.com"));
        assert_ne!(site("http://localhost:3000"), site("http://localhost:4000"));
    }

    #[test]
    fn only_web_pages_can_be_opened() {
        for bad in [
            "file:///etc/passwd",
            "javascript:alert(1)",
            "data:text/html,x",
            "chrome://settings",
            "selancar://x",
            "about:blank",
            "blob:https://a.com/1",
            "view-source:https://a.com",
        ] {
            assert!(web_address(bad).is_err(), "{bad}");
        }
        assert_eq!(web_address("https://bank.com@evil.com"), Err(BadAddress::HasLogin));
        assert_eq!(web_address("wikipedia.org/wiki/Wave").unwrap().as_str(), "https://wikipedia.org/wiki/Wave");
    }

    #[test]
    fn knows_what_is_on_the_own_network() {
        for (address, place) in [
            ("http://127.0.0.1:11434", Place::ThisComputer),
            ("http://localhost", Place::ThisComputer),
            ("http://[::1]:80", Place::ThisComputer),
            ("http://[::ffff:127.0.0.1]", Place::ThisComputer),
            ("http://192.168.1.1", Place::HomeNetwork),
            ("http://nas.local", Place::HomeNetwork),
            ("http://169.254.169.254", Place::HomeNetwork),
            ("https://example.com", Place::Internet),
            ("http://8.8.8.8", Place::Internet),
        ] {
            assert_eq!(place_of(&Url::parse(address).unwrap()), place, "{address}");
        }
    }

    #[test]
    fn a_limit_to_sites_holds() {
        let sites = ["example.com".to_owned(), "127.0.0.1:8080".to_owned()];
        for good in ["https://example.com/a", "http://mail.example.com", "https://EXAMPLE.com.", "http://127.0.0.1:8080/x"] {
            assert!(is_on(good, &sites), "{good}");
        }
        for bad in ["https://badexample.com", "https://example.com.bad.net", "http://127.0.0.1:9090", "https://example.com@bad.net", "file:///example.com", ""]
        {
            assert!(!is_on(bad, &sites), "{bad}");
        }
        assert!(!is_on("https://example.com", &["".into()]));
    }

    #[test]
    fn finds_sites_the_person_named() {
        assert_eq!(sites_in("Compare shopee.co.id, and https://www.tokopedia.com/laptop."), ["shopee.co.id", "tokopedia.com"]);
        assert!(sites_in("Read file.txt e.g. version 1.2 and mail bob@example.com").is_empty());
    }
}
