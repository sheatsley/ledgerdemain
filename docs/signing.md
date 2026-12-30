# Signing

`make release` signs the app with a self-signed code signing certificate from the login keychain, `Ledgerdemain Self-Signed` unless `SIGN_IDENTITY` names another. `make build` and `make run` sign ad hoc. macOS remembers what an app may do (Reminders access, its keychain items) by its signature. An ad-hoc signature changes with every build, so each update counted as a new app; a signature from the same certificate doesn't. It is not a Developer ID: Gatekeeper still blocks the app the first time, and the app is still not notarized.

## Only releases use the certificate

Whatever is signed with the certificate is the installed app to macOS, with its Reminders access and its sign-ins. So only `make release` uses it, which builds nothing but `main`. What enforces that is the key's **Access Control** in Keychain Access (below), which asks before each use; the scripts only follow it. A test build is a new app each time: macOS asks for Reminders access and for the sign-ins again. Choose **Allow** or **Deny** there, not **Always Allow**. If you add or change a source in a test build, the installed app has to ask for that sign-in afterwards.

## Make the certificate once

On the Mac that builds releases:

1. Keychain Access > **Keychain Access > Certificate Assistant > Create a Certificate…**
2. **Name** `Ledgerdemain Self-Signed`, **Identity Type** Self-Signed Root, **Certificate Type** Code Signing. Check **Let me override defaults**, then **Continue**.
3. **Validity Period (days)**: `7300` (20 years). A new certificate is a new signature, and the app would have to be allowed again. Keep the other defaults, and put it in the **login** keychain.
4. Check it: `security find-identity -p codesigning` lists `"Ledgerdemain Self-Signed"`. It may say `CSSMERR_TP_NOT_TRUSTED`; that's fine for signing.
5. Back it up: in Keychain Access, **File > Export Items…** the certificate with its private key as a `.p12`, with a password, somewhere safe (not in a repo). Without it, a new Mac means a new certificate.

Each release asks whether `codesign` may use the key: choose **Allow**. If anything else asks for this key, `make build` and `make run` included, choose **Deny**. With **Always Allow**, anything that runs on the Mac, a build script on a branch included, could sign with the certificate unasked. To take back an earlier **Always Allow**: in Keychain Access, open the private key `Ledgerdemain Self-Signed`, and under **Access Control** choose **Confirm before allowing access** and remove `codesign` from the list.

## After the first signed version

The update from an ad-hoc signed version to the first signed one still counts as a new app, once: allow Reminders, and the keychain prompt for the sign-ins, one last time. Check a build's signature with `codesign -dv --verbose=2 build/Ledgerdemain.app` (look for `Authority=Ledgerdemain Self-Signed`) and `codesign -d -r- build/Ledgerdemain.app`, whose designated requirement names the certificate.
