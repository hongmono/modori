/** One home or phone usually holds a whole IPv6 /64, so count that as one network. */
export function network(ip: string) {
  if (!ip.includes(":")) return ip;
  const [head, tail] = ip.split("::").map((half) => half.split(":").filter(Boolean));
  const zeros = tail ? Array(Math.max(0, 8 - head.length - tail.length)).fill("0") : [];
  return [...head, ...zeros, ...(tail ?? [])].slice(0, 4).join(":");
}
