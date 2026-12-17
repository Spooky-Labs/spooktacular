# Contributing to Spooktacular

Use [issues](https://github.com/Spooky-Labs/spooktacular/issues) for reproducible bugs and proposals. For a vulnerability, follow the [security policy](SECURITY.md).

## Build locally

Use an Apple silicon Mac with macOS 27 or later, Xcode 27, Ruby 3.3 and Bundler. Fork the repository and create a branch for your change. From the checkout, run the following commands.

```sh
xcodebuild -version
bundle install
bundle exec fastlane mac build
```

The build checks both products without distribution credentials. Running a VM also requires a properly signed daemon with virtualization and vmnet entitlements. You can use the [published package](https://github.com/Spooky-Labs/spooktacular/releases/latest) for a first installation on a clean host.

## Submit a change

Keep the pull request focused on a single behavior. Describe the command you tried, the expected result and the check you ran. Include tests for public behavior when working on a branch with the SwiftPM test suite. Run `swift test` there. Identify any live VM checks separately.

Update CLI help and README examples when a command changes. Use fictitious hostnames and addresses in examples. Exclude credentials, provisioning profiles, guest images and personal logs. Follow the [code of conduct](CODE_OF_CONDUCT.md).

## Documentation and website

Open `docs/index.html` locally to try the simulated shell and network map. The demo runs entirely in the browser. Check keyboard navigation, a narrow screen and reduced motion if you change it. Run the same local checks as the Docs workflow with Ruby and Node.js.

```sh
ruby .github/scripts/check-docs.rb
node --check docs/design/components.js
node --check docs/playground.js
```

## Check documentation and recipes on Linux or macOS

With Ruby, Node.js and Python 3.10 or later installed, run from the repository root.

```sh
python3 -m venv build/checks
. build/checks/bin/activate
python3 -m pip install --require-hashes --only-binary=:all: -r .github/scripts/requirements.txt
bash .github/scripts/check-contributor.sh
```

To refresh the validator lock, put the selected `jsonschema==VERSION` requirement in `build/recipes.in` and run `uv pip compile --no-header --no-annotate --universal --generate-hashes --python-version 3.10 build/recipes.in -o .github/scripts/requirements.txt`. Review dependency changes before merging.

Run `ruby .github/scripts/agent-index.rb` when changing the CLI version or documentation index. Keep recipe cases in `Environments/tests/validation.json` aligned with the Swift decoder. Full Swift tests and DocC use the macOS SDK.
