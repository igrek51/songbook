import ipaddress
import os

from fastapi import Request

IPAddress = ipaddress.IPv4Address | ipaddress.IPv6Address
IPNetwork = ipaddress.IPv4Network | ipaddress.IPv6Network

DEFAULT_TRUSTED_PROXY_CIDRS = (
    '127.0.0.0/8',
    '::1/128',
    '10.0.0.0/8',
    '172.16.0.0/12',
    '192.168.0.0/16',
)


def _normalize_ip(ip_obj: IPAddress) -> IPAddress:
    if isinstance(ip_obj, ipaddress.IPv6Address) and ip_obj.ipv4_mapped is not None:
        return ip_obj.ipv4_mapped
    return ip_obj


def _parse_ip(raw: str | None) -> IPAddress | None:
    if not raw:
        return None
    candidate = raw.strip()
    if not candidate:
        return None
    try:
        return _normalize_ip(ipaddress.ip_address(candidate))
    except ValueError:
        return None


def _get_trusted_proxy_networks() -> tuple[IPNetwork, ...]:
    raw = os.environ.get('TRUSTED_PROXY_IPS')
    entries = DEFAULT_TRUSTED_PROXY_CIDRS if raw is None else [part.strip() for part in raw.split(',') if part.strip()]
    networks: list[IPNetwork] = []
    for entry in entries:
        try:
            networks.append(ipaddress.ip_network(entry, strict=False))
        except ValueError:
            continue
    return tuple(networks)


def _is_trusted_proxy(ip_obj: IPAddress, trusted_nets: tuple[IPNetwork, ...]) -> bool:
    return any(ip_obj in net for net in trusted_nets)


def get_client_ip(request: Request) -> str | None:
    peer_host = request.client.host if request.client is not None else None
    peer_ip = _parse_ip(peer_host)
    trusted_nets = _get_trusted_proxy_networks()

    if peer_ip is None or not _is_trusted_proxy(peer_ip, trusted_nets):
        return str(peer_ip) if peer_ip is not None else peer_host

    x_forwarded_for = request.headers.get('X-Forwarded-For')
    if x_forwarded_for:
        hops = x_forwarded_for.split(',')
        leftmost_trusted: IPAddress | None = None
        rightmost_invalid = False
        for hop in reversed(hops):
            hop_ip = _parse_ip(hop)
            if hop_ip is None:
                rightmost_invalid = True
                break
            if not _is_trusted_proxy(hop_ip, trusted_nets):
                return str(hop_ip)
            leftmost_trusted = hop_ip
        if not rightmost_invalid and leftmost_trusted is not None:
            return str(leftmost_trusted)

    x_real_ip = request.headers.get('X-Real-IP')
    real_ip = _parse_ip(x_real_ip)
    if real_ip is not None:
        return str(real_ip)

    return str(peer_ip)
