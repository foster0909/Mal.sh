malcap.sh: quick malware lab capture helper

- Captures target VM traffic to a timestamped PCAP via tcpdump
- Optionally runs DNSChef to sinkhole DNS to a host IP
- Stores state (PIDs, output paths) under ~/.local/state/malcap by default

Requirements:
- tcpdump
- sudo access
- dnschef (optional) if using --dnschef
