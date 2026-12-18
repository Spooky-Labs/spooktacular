# ``SpookCore/Manager``

Follow a machine from a validated request to the final runtime callback in <doc:Lifecycle>.

The manager reserves a VM name before changing its files or runtime. A ``/SpookCore/GuestSession`` holds the runtime and attached disks from the start of boot through shutdown. If a stop callback arrives during boot, the manager checks the session before saving first-boot state or reporting success.

``/SpookCore/Hardware`` prepares installation media. ``/SpookCore/MachineFiles`` handles records, catalogs and snapshot replacement. ``/SpookCore/GuestVolumeReader`` checks a dedicated volume against its registration. During a move, ``/SpookCore/GuestStorage`` stages the files and calls back into the manager to commit the registration.

## Topics

### Load and operate the library

- ``init(root:operatorID:makeGuest:fetchImage:routes:resolveMount:checkSpace:readGreeting:maintenance:)``
- ``handle(_:image:)``

### Handle guest termination

- ``guestDidStop(_:)``
- ``guestStopped(_:)``
- ``virtualMachine(_:didStopWithError:)``
