import Foundation

extension GuestScript {
    /// Fixed guest filename beneath Library.
    static let script = "spooktacular-user-data.sh"
    /// Fixed guest LaunchDaemon filename.
    static let job = "com.spooktacular.user-data.plist"

    /// The guest owns this job. A claim prevents reruns after interrupted or failed workloads.
    static func launchJob(user: String) throws -> Data {
        guard validIdentifier(user) else { throw Failure("Invalid first-boot account.") }
        let command = """
        set -eu
        umask 077
        export PATH=/usr/bin:/bin:/usr/sbin:/sbin
        test "$(/usr/sbin/sysctl -n kern.hv_vmm_present)" = 1 || exit 78
        state=/private/var/db/com.spooktacular.user-data
        /bin/mkdir "$state" || exit 73
        finish() {
            rc=$?
            printf '%s\\n' "$rc" > "$state/exit-code" || true
            /bin/rm -f /Library/LaunchDaemons/\(job) /Library/\(script)
        }
        trap finish EXIT
        for ((i=0; i<180; i++)); do
            if /usr/bin/id -u "$1" >/dev/null 2>&1 && test -d "/Users/$1"; then
                SPOOK_GUEST_USER="$1" /bin/bash /Library/\(script)
                exit 0
            fi
            /bin/sleep 1
        done
        exit 75
        """
        let plist: [String: Any] = [
            "Label": "com.spooktacular.user-data", "RunAtLoad": true,
            "ProgramArguments": ["/bin/bash", "-c", command, "spook-user-data", user]
        ]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }
}
