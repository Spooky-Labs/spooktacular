# ``SpookCore/Manager``

Follow a machine from a validated request to the final runtime callback in <doc:Lifecycle>.

## Topics

### Load and operate the library

- ``init(root:operatorID:makeGuest:fetchImage:routes:resolveMount:checkSpace:maintenance:)``
- ``validName(_:)``
- ``handle(_:image:)``

### Handle guest termination

- ``guestDidStop(_:)``
- ``guestStopped(_:)``
- ``virtualMachine(_:didStopWithError:)``
