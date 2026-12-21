# Building a release

The native app uses Apple's Swift compiler. Portable source runs with standard Python and Tk. The prebuilt portable Mac edition additionally bundles the Python runtime.

Run from a clean checkout. Use a new output directory, without local plans or credentials. Never copy the application support directory into a package.

## Native Mac

```sh
bash IdleTokenSource/build.sh
codesign --verify --strict "dist/Idle Token.app"
ditto -c -k --keepParent --norsrc "dist/Idle Token.app" IdleToken-macOS-arm64.zip
```

## Portable

Use an isolated Python environment on the target operating system.

```sh
python -m unittest discover -s portable -v
python -m pip install pyinstaller==6.22.3
python -m PyInstaller --clean --noconfirm --windowed --onedir --name IdleToken portable/desktop.py
python -m PyInstaller --clean --noconfirm --onefile --name idle-token-status portable/statusline.py
```

On Mac, put the resulting app, helper, project license and notices for bundled libraries into a Portable folder. Verify the application and test a clean extraction before zipping the directory with ditto. On Windows, a native executable build must retain the whole onedir tree. The Windows Python ZIP in this release instead includes Start.cmd, desktop.py, providers.py, statusline.py and the project license. No Python interpreter is bundled with it.

## Publishing

Check that the app version matches the tag. Test the actual ZIPs, generate SHA256SUMS.txt with `shasum -a 256 *.zip`, then attach the archives and checksums to a GitHub release. Verify downloads from a signed-out session and update the README when filenames change.

[build.yml.example](build.yml.example) is an inactive GitHub Actions example, not part of the current release process. Its Windows target is an executable package. Before adopting it, review runner versions, dependencies, release permissions, third-party notices and README links. Publishing is currently manual.
