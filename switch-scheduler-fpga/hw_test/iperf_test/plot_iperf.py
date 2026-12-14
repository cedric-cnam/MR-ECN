import os
import json
import matplotlib.pyplot as plt
from collections import defaultdict

def parse_throughput(filepath):
    with open(filepath) as f:
        data = json.load(f)

    try:
        base_time = data["start"]["timestamp"]["timesecs"]
        intervals = data["intervals"]
    except KeyError as e:
        print(f"Missing expected key in {filepath}: {e}")
        return {}

    throughput = {}
    for i, interval in enumerate(intervals):
        t = base_time + i  # use integer seconds for time key
        bps = interval["sum"]["bits_per_second"]
        throughput[t] = bps / 1e6  # Convert to Mbps

    return throughput

def collect_all_throughputs(log_dir):
    all_throughput = {}
    min_time = float('inf')
    max_time = 0

    for fname in sorted(os.listdir(log_dir)):
        if not fname.endswith(".json"):
            continue
        vlan = fname.split("vlan")[-1].split(".")[0]
        path = os.path.join(log_dir, fname)
        tput = parse_throughput(path)
        if not tput:
            continue
        all_throughput[vlan] = tput
        times = tput.keys()
        if times:
            min_time = min(min_time, min(times))
            max_time = max(max_time, max(times))

    full_times = list(range(min_time, max_time + 1))
    return all_throughput, full_times

def compute_percentages(all_throughput, times):
    percentages = defaultdict(list)

    for t in times:
        total_bw = sum(all_throughput[vlan].get(t, 0.0) for vlan in all_throughput)
        for vlan in all_throughput:
            bw = all_throughput[vlan].get(t, 0.0)
            pct = (bw / total_bw * 100.0) if total_bw > 0 else 0.0
            percentages[vlan].append(pct)

    return percentages, times

def plot_stacked_percentages(percentages, times):
    vlans = sorted(percentages.keys(), key=int)
    values = [percentages[vlan] for vlan in vlans]

    plt.figure(figsize=(12, 6))
    plt.stackplot(times, values, labels=[f"VLAN {v}" for v in vlans])

    plt.xlabel("Time (s)")
    plt.ylabel("Throughput Share (%)")
    plt.title("Stacked Throughput Percentage Over Time")
    plt.legend(loc="upper left")
    plt.ylim(0, 100)
    plt.grid(True)
    plt.tight_layout()
    plt.show()

def main():
    log_dir = "logs"
    all_throughput, times = collect_all_throughputs(log_dir)
    percentages, times = compute_percentages(all_throughput, times)
    plot_stacked_percentages(percentages, times)

if __name__ == "__main__":
    main()
