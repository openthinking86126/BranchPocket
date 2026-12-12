# Contributing

Start with [the behavior matrix](docs/verification.md) and describe the behavior your change affects. Use synthetic data for demos and temporary Git repositories for tests. Never attach your development credentials, signing files, raw diagnostics or screenshots of personal projects.

## Local checks

~~~sh
/usr/bin/python3 -B -m unittest discover -s server/tests -v
./scripts/build-mac.sh
/usr/bin/python3 -B scripts/check-package.py
(cd android && ./gradlew testDebugUnitTest assembleDebug lintDebug)
~~~

Use a fresh simulator in Xcode. Run BranchPocketTests, then testDemoScreens, testProgressiveRepositoryLoading and testPairingScreen in BranchPocketUITests. The other UI tests require a prepared disposable environment, may capture screenshots and can change shared groups. Never point them at a personal workspace.

The design fixture lives behind the Debug launch argument --design-fixture. It supports browsing the PaperGarden example. Regenerate icons with ImageMagick 7 and ./scripts/icons.sh. Regenerate the Xcode project with XcodeGen after changing project.yml.

Review the staged diff and author identity before submitting a change. Contributions are covered by the project’s MIT license.
