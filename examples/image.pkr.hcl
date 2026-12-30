# Build on a Mac. Publish only an unbooted guest.
packer {
  required_version = ">= 1.11.0"
}

variable "reference" {
  type        = string
  description = "Destination OCI repository and a new version tag"
  validation {
    condition     = can(regex("^[a-z0-9.-]+(:[0-9]+)?/[a-z0-9._/-]+:[a-zA-Z0-9._-]+$", var.reference))
    error_message = "Use a tagged registry reference without credentials."
  }
}

source "null" "macos" {
  communicator = "none"
}

build {
  sources = ["source.null.macos"]
  provisioner "shell-local" {
    environment_vars = ["DESTINATION=${var.reference}"]
    inline = [
      "set -eu",
      "umask 077",
      "seed=seed-$(uuidgen | tr A-Z a-z)",
      "echo Building $seed",
      "spook create $seed --disk 64G --no-remote-login --no-input",
      "spook template create $seed-base --from $seed --no-input",
      "spook image push $seed-base \"$DESTINATION\" --json --no-input > $seed.tmp",
      "mv $seed.tmp $seed.json",
      "echo Published. Save $seed.json with the build artifacts.",
      "spook template rm $seed-base --yes --no-input",
      "spook rm $seed --yes --no-input"
    ]
  }
}
