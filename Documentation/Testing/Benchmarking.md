# Benchmark on AWS

Measure how a macOS VM compares with its EC2 Mac host. Start with the same four CPU workers on both machines, then compare sequential I/O on the same EBS volume.

## Identify the host and disk

Start with [Deploy on AWS EC2 Mac](../Guides/AWS.md) and a disposable macOS VM with SSH access. Set up [operator-managed access](../Guides/GuestAccess.md) before timing. The examples use your host’s `ssh` command. Use a quiet host. Pause builds, downloads and backups. For a disk comparison, choose a persistent VM on a dedicated test volume. If your guests share root EBS, you can still run the CPU test. Leave the root volume settings alone.

**On the Mac**, replace `build` with the guest name. Record the instance type, host and guest OS builds, vCPUs, memory, disk placement and available space.

```shell
vm=build
spook --version
spook inspect "$vm"
spook ps -a
sw_vers
sysctl -n hw.logicalcpu
diskutil list
diskutil apfs list
```

**In AWS**, open EC2 → Instances → Storage. Match the attached volume ID to the [NVMe serial number](https://docs.aws.amazon.com/ebs/latest/userguide/identify-nvme-ebs-device.html) on the Mac. Use `ioreg -r -c IONVMeController -l` and the APFS container’s physical store. Device numbers can change after a reboot. Stop if the mapping is uncertain.

In a shell with AWS CLI read access, substitute your Region and volume ID. Save the output for the comparison. Keep AWS credentials outside the guest.

```shell
region=us-west-2
volume=vol-REPLACE_ME
aws ec2 describe-volumes --region "$region" --volume-ids "$volume" \
  --query 'Volumes[].{Type:VolumeType,GiB:Size,IOPS:Iops,MiBps:Throughput,Instance:Attachments[0].InstanceId}' \
  --output table
```

## Compare four CPU workers

Use a guest with at least four vCPUs. With the guest stopped, run the host command three times. Use the same OpenSSL version, algorithm, process count and buffer size for each comparison.

```shell
/usr/bin/openssl version
/usr/bin/openssl speed -elapsed -multi 4 sha256
```

Start the provisioned guest on its own. Wait for Remote Login and verify the guest fingerprint with your own SSH client. Replace `developer` if you chose another username. Check all four vCPUs are available. Repeat the last command three times.

```shell
spook run "$vm"
ssh "developer@$(spook ip "$vm")" sw_vers
ssh "developer@$(spook ip "$vm")" sysctl -n hw.logicalcpu
ssh "developer@$(spook ip "$vm")" /usr/bin/openssl version
ssh "developer@$(spook ip "$vm")" /usr/bin/openssl speed -elapsed -multi 4 sha256
```

Record the rightmost value in the final `sha256` row for each run. It combines all four workers. On macOS, a suffix of `k` means thousands of bytes per second. Divide by 1,000 to report MB/s. Compare the median of each set. This measures hashing throughput. To estimate CI speed, also time the same clean build at the same commit with the same Xcode version and cache policy.

## Measure sequential disk I/O

Stop the guest cleanly using [Stop and restart a guest safely](../Guides/Lifecycle.md) and confirm its state with `spook ps -a`. Keep the EBS volume mounted. Choose an existing, private scratch directory on that volume, outside the VM directory. Ask the volume owner to prepare one if needed. Never write directly to a device or change permissions on the volume root.

**On the host**, replace both example paths. Check that the mount point, UUID and filesystem match your inventory. Allow at least 8 GiB free on both the guest and backing volume, plus space for sparse disk growth and snapshots.

```shell
diskutil info /Volumes/Build
df -h /Volumes/Build/bench
```

**In each test shell**, paste this function once. It creates a private temporary directory, repeats a 64 MiB random block to write 4 GiB, flushes the file, reads it back and removes its own files. The direct flags request local cache bypass. Other layers can still cache data.

```shell
bench_disk() (
  set -euo pipefail
  umask 077
  cd "${1:?Pass a writable scratch directory}"
  df -k . | awk 'END { exit ($4 < 8388608) }' ||
    { echo "Need 8 GiB free" >&2; exit 1; }
  work=$(mktemp -d ./spook-bench.XXXXXXXX)
  trap 'rm -f "$work/seed" "$work/data"; rmdir "$work"' EXIT
  dd if=/dev/urandom of="$work/seed" bs=1m count=64 2>/dev/null
  date -u
  echo "Write 4 GiB and flush"
  for ((i=0; i<64; i++)); do
    cat "$work/seed"
  done | dd of="$work/data" bs=1m iflag=fullblock oflag=direct conv=fsync
  test "$(stat -f %z "$work/data")" = 4294967296
  date -u
  echo "Read 4 GiB"
  dd if="$work/data" of=/dev/null bs=1m iflag=direct
  date -u
)
```

Run the function three times on the host, one run at a time. Save both `bytes transferred` lines and the UTC timestamps. Reject a run if a command fails or either transfer reports fewer than 4,294,967,296 bytes.

```shell
bench_disk /Volumes/Build/bench
```

Then start the VM and open its shell from the host.

```shell
spook run "$vm"
ssh "developer@$(spook ip "$vm")"
```

**Inside the guest**, confirm that the home directory is on the virtual boot disk. Paste the same function above, then run it three times here. Use `exit` to return to the host.

```shell
df -h "$HOME"
bench_disk "$HOME"
```

The guest writes to its own filesystem. A shared host folder would measure a different path. Repeat the host and VM pair for each dedicated volume. Keep other guests stopped throughout each pair.

## Separate first-write latency from throughput

The function writes a seed file before timing the transfer. Its write rate includes feeding that file through the pipeline and flushing the output. Use it for sustained throughput. It cannot tell you how long the first write after boot took.

To investigate a slow first run, use a separate test on a disposable disk. Prepare the input in memory before timing. Record the elapsed time since boot and keep the block size, total bytes, cache policy and flush operation identical. Alternate a new file and a rewrite of an existing file across boots. Time opening the file, the first write, the remaining writes, flushing and closing separately with a monotonic clock. Check all return values and the final byte count.

Keep the first trial in your notes even when reporting medians. A slow pipeline can reflect CPU or input contention. A short burst can reflect buffering. A guest flush time alone cannot establish when data reached persistent storage.

## Read the results

Divide the bytes per second printed by `dd` by 1,048,576 to get MiB/s. For example, 131,072,000 bytes/s equals 125 MiB/s, the [gp3 baseline](https://docs.aws.amazon.com/ebs/latest/userguide/general-purpose.html). Compare reads and writes separately. Keep the range alongside each median so a single fast run cannot hide variation.

```text
Host type / OS / guest OS / vCPUs / memory
Volume alias / type / provisioned IOPS / MiB/s
UTC window | host or VM | trial | SHA-256 MB/s | write MiB/s | read MiB/s
Guest share (%) = 100 × guest median / host median
```

If both sides cluster near the configured rate, check [CloudWatch metrics for the volume](https://docs.aws.amazon.com/ebs/latest/userguide/using_cloudwatch_ebs.html). Compare the sums of `VolumeReadBytes` and `VolumeWriteBytes` with the transferred bytes. For a sustained test, divide the sum by the period in seconds to get bytes/s. A short run can occupy only part of a minute. Repeat across several complete periods before comparing sustained rates.

Check `VolumeThroughputExceededCheck` and `VolumeIOPSExceededCheck` where available. Missing data is inconclusive. If several disks slow down together, compare their combined traffic, including root, with the [instance’s EBS limit](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ebs-optimized.html).

## Record a comparable result

Keep the raw output privately with your setup notes. Use one row for each host or guest trial. A failed transfer invalidates that trial even if the timer printed a rate.

| Record | Why it matters |
| --- | --- |
| Host model, OS builds, guest vCPUs, memory and active workloads | Identify scheduling and resource differences. |
| Disk location, snapshot origin, provisioned IOPS and MiB/s | Confirm the host and guest used the same storage path. |
| Trial order, elapsed time since boot, bytes and flush settings | Separate startup effects from sustained throughput. |
| Median and range for each side | Compare like units and keep variation visible. |

Calculate guest throughput as a percentage of host throughput by dividing the guest median by the matching host median and multiplying by 100. Include the absolute rates. Similar percentages can hide a saturated volume.

## Test a higher gp3 setting

Increasing throughput incurs [additional charges](https://aws.amazon.com/ebs/pricing/). This experiment is optional. Use an approved disposable gp3 volume and record its original settings first.

1. Pick one volume to change. Leave the second volume at its original settings as a control if you have one. Check that the requested rate fits the volume’s provisioned IOPS and the host’s available EBS bandwidth.
2. In EC2 → Volumes, select the verified test volume and choose **Modify volume**. Change only throughput, for example from 125 to 250 MiB/s. If infrastructure as code owns the volume, make the change there instead.
3. Wait for the modification to reach `completed`. Repeat the host and guest disk tests with the same file size and the same workload. Compare each volume with its own earlier results.
4. Restore the original throughput through the same management path. Verify the final setting with the read-only query above. [AWS limits volume modifications](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-modify-volume.html), so allow time and quota for the return change.

If the host and guest both improve, measure whether the faster volume also shortens your build. If only the host improves, check guest CPU, free space and cache behavior before paying for more throughput. Stop disposable guests cleanly and review any remaining host, volume and snapshot charges.
