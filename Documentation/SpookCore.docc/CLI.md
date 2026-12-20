# ``SpookCore/CLI``

To follow one invocation across both processes, see <doc:Architecture>.

## Topics

### Parse and dispatch

- ``parse(_:)``
- ``showHelp()``
- ``run(_:)``
- ``perform(_:)``
- ``send(_:image:deadline:script:)``
- ``inspect(_:)``
- ``sendAsync(_:deadline:)``
- ``inspectAsync(_:deadline:)``

### Manage machines

- ``create(_:)``
- ``install(_:image:script:)``
- ``startMachine(_:wait:setupPath:seconds:piped:restart:force:viaSSH:volumes:share:firstKeys:sudoStdin:authenticated:)``
- ``controlMachine(_:_:force:viaSSH:sudoStdin:)``
- ``shutdown(_:force:viaSSH:sudoStdin:timeout:)``
- ``manageStorage(_:)``
- ``validateMountPath(_:)``

### Install and publish environments

- ``launchEnvironment(_:)``
- ``applyEnvironment(_:to:pinned:)``
- ``publishEnvironment(_:)``
- ``downloadEnvironment(_:)``

### Access the guest

- ``checkSSHGuest(_:boot:)``
- ``waitForSSH(_:timeout:provisioning:expectedBoot:)``
- ``waitForProvisioningExchange(_:boot:deadline:)``
- ``provision(_:)``
- ``addAccount(_:)``
- ``executeRemote(_:)``
- ``copyFiles(_:)``

### Check the host and inventory

- ``hostInfo()``
- ``hostChecks(storage:)``
- ``reportChecks(_:)``
- ``listMachines(network:all:)``
- ``renderMachines(_:network:all:)``
- ``configList()``
- ``configChange(_:value:)``

### Monitor changes

- ``dashboard(interval:guest:)``
- ``dashboardRows(_:selected:width:height:notice:)``
- ``stats(_:)``
- ``history(_:since:follow:)``
- ``watch(interval:all:)``
- ``ticks(every:)``
- ``checkInterval(_:)``
- ``duration(_:)``

### Format output

- ``message(_:_:)``
- ``result(_:_:)``
- ``table(_:)``
- ``json(_:)``
