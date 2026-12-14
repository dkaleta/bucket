# Energy for Mac, iPhone and iPad

A native Swift 6 / SwiftUI monitor for a TINETZ grid meter and one European Eve Energy socket over Thread. The Mac joins an additional Matter fabric through the temporary pairing window opened in Apple Home. The app reads the socket over the local network and keeps its history in SwiftData. The Apple TV supplies Thread routing.

## Run on your devices

Open `Energy.xcodeproj` in Xcode and choose the **Energy** scheme. Select My Mac, a registered iPhone or an iPad and run. Use the same development team and bundle identifier on all devices for the shared Keychain group and iCloud key-value store. Requires macOS 15.4 or iOS/iPadOS 18.4 or later. Development builds need a valid provisioning profile and may need reinstalling when it expires. To build the signed Mac app from the terminal, run

```sh
xcodebuild -project Energy.xcodeproj -scheme Energy -configuration Release \
  -destination 'platform=macOS' -derivedDataPath .build/Mac -allowProvisioningUpdates build
open '.build/Mac/Build/Products/Release/Eve Energy Diagnostics.app'
```

The older `Packaging/build-app.sh` builds a Mac-only Swift package without device sharing. Keep the Xcode build installed for mobile updates.

## TINETZ sign-in on Mac, iPhone and iPad

Choose **Settings → Whole home · TINETZ → Sign in to TINETZ**. The first time you upgrade from the web login, enter your email and password once. Existing Mac readings and the selected meter stay in place. If prompted for a meter link, copy the address of the meter detail page from the TINETZ Netzkundenportal, including the contract selection. Confirm the grid import series (Bezug or Verbrauch) and its unit. A tariff-specific reading may represent only part of the total. Do not select Einspeisung for household consumption.

After a successful meter read and series selection, the app saves the email, password, meter and series as one synchronizable, app-private Keychain item. Enable **Passwords & Keychain** on devices using the same Apple Account. Each device signs in independently and builds its own meter history. The Mac can be off. Check **Last direct sync** in Settings. If your password changes, **Update login** replaces the shared item after successful verification.

The app uses [Cognito SRP](https://docs.aws.amazon.com/cognito/latest/developerguide/amazon-cognito-user-pools-authentication-flow-methods.html) and the [epilot meter API](https://docs.epilot.io/docs/sdk/clients/customer-portal/). The network client uses a memory-only ID token, disables cookies and redirects, and reauthenticates before expiry or once after a 401/403. A rejected login pauses retries for that login on the device. Additional account verification may require the TINETZ website. The public Cognito client, pool and epilot extension IDs in `TinetzAPI.swift` may need updating if TINETZ changes its configuration.

**Disconnect this device** removes local meter history and pauses use of the shared login on that device. **Disconnect and delete shared login** also deletes the Keychain item across synced devices. Other devices keep their downloaded readings. Neither action removes Matter pairing or socket history.

## Optional Eve socket sharing

The Mac can publish a compressed AES-GCM encrypted snapshot of Eve samples, firmware and the electricity rate. A separate random encryption key syncs via iCloud Keychain. In Mac **Settings → Apple devices**, enable sharing and choose **Send current readings**. On iPhone or iPad, open **Settings → Socket backup · iCloud → Check for updates**. This feature requires iCloud Drive and the Mac app to be open for new samples. The snapshot may omit older socket samples to fit the iCloud key-value store. Turn off **Receive socket history from Mac** and choose **Clear downloaded copy** to remove an offline copy.

For independent, live socket readings, choose **Pair this device** with a fresh secondary pairing code from Apple Home. Each device keeps its own Matter identity. A direct socket connection takes priority over shared samples.

## Set up the Mac

In Apple Home, choose the socket’s settings and turn on pairing mode. Enter that secondary code in the app’s Settings. Allow macOS local network access. The app commissions directly using Matter and displays MatterSupport system setup availability in Diagnostics. The system setup sheet is optional for this code-based commissioning path.

The **Eve socket** page shows historical energy estimates, time coverage for the selected range and current subscription readings. Select a chart bar and expand Measurements to inspect its source samples. The chart shows estimated cost for each selected hour or day and the overview periods. Settings defaults to the December 2026 Aschau im Zillertal household benchmark of €0.211476/kWh, with an optional EUR/kWh override. All periods use the selected flat rate. CSV exports use UTC timestamps and keep absent measurements empty.

## Whole-home comparison

The first sync requests daily readings for the current month and the preceding twelve months. Subsequent refreshes check the two most recent months when the Mac window opens, every six hours while it stays open, and when the iOS app launches or returns to the foreground. Use the toolbar to refresh both sources or **Settings → Reload 13 months** for older corrections. If TINETZ rejects an older month after recent readings have synced, Settings shows the first unavailable month. Day view can request quarter-hourly or hourly readings when available. The grid total always comes from daily meter readings. A blank interval means no reading. Today is excluded because meter data usually arrives the next day.

- **Whole home** shows grid imports, which include socket use supplied by the grid. Solar generation or battery discharge can make imports lower than household consumption.
- **Eve socket** shows the estimated consumption covered by consecutive samples on days with meter readings. The percentage uses that recorded estimate divided by the reported grid total. With gaps, the percentage can understate actual socket usage.
- **Rest of home** subtracts estimated socket use from the meter total. **Unattributed** includes any gaps in socket coverage. When the estimate exceeds imports on a day, the affected comparison is withheld. Both sources use the same configured rate for cost estimates.
- Switch to **Socket only** to rescale the chart for small loads without changing the comparison period. Click a bar to inspect its values and use **View month** or **View day** to drill down. Home periods follow Europe/Vienna, including clock changes. The socket-only chart follows the Mac’s calendar.

The Mac keeps meter data in `~/Library/Application Support/local.socketinfo.diagnostics/Tinetz.json`. An optional `MeterLink.txt` in the same folder can provide the initial URL. The iOS app uses its private Application Support directory. The old dedicated WebKit store is cleared when replacing the web login or disconnecting.

Run `swift test` for measurement, calendar, archive and native login tests. The sign-in tests use synthetic data, an independent Cognito proof vector, and a simulated service for renewal and rejected credentials.

## Physical verification

On December 11, 2026 the diagnostic build commissioned a physical socket running firmware 3.5.0. It discovered the history cluster on endpoint 1 and downloaded 4,033 entries (14,592–18,624) on the first synchronization. They spanned November 13 through December 11, before and after the app was installed. Regular samples on this device were typically ten minutes apart. At initial sync the December 10 power integral was approximately 0.002 kWh over 23.8 hours of covered intervals. An independent daily total from the official Eve app was unavailable for comparison.

## History wire format

The decoder uses little-endian lengths, indices and timestamps inside Matter octet strings. Discovery reads the global AttributeList across all endpoints and clusters. A wildcard read of all values could advance the socket’s history cursor.

| Attribute in cluster 0x130AFC01 | ID | Operation |
| --- | --- | --- |
| HistoryStatus | 0x130A0002 | Read |
| HistoryEntries | 0x130A0003 | Read pages |
| HistoryRequest | 0x130A0004 | Write starting entry |
| HistorySetTime | 0x130A0005 | Unused |

Status contains elapsed seconds, clock offset and reference seconds (three 32-bit words), a count of tag/width pairs and the pairs themselves. The following fields give the occupied count, capacity (16-bit), first entry and oldest relative time (32-bit), then flags. The snapshot ends at first + count, exclusive. A request is `01 FF`, a 32-bit starting entry, then `00`. Each page holds length-prefixed records with a 32-bit entry ID, 32-bit relative time and a field bitmap. Bits select fields in signature order. Known two-byte measurement fields use signed little-endian integers per the reference decoder. Raw frames preserve unknown fields and reference records.

| Tag | Reference decoder interpretation |
| --- | --- |
| 0x0B | Power, raw / 10 W |
| 0x0C | Voltage, raw / 10 V |
| 0x0D | Current, raw / 100 A |
| 0x0E | Socket state, one byte |
| 0x07 | “Consumption”, raw / 10. Its energy semantics are unverified. Exported separately. |

Device time is January 1, 2001 UTC + reference + relative seconds − offset. For firmware returning reference zero, the app estimates wall time using Mac time at the status read minus the difference between status elapsed time and entry elapsed time. CSV marks these rows. The physical run had a populated reference clock. The reference clock-write format is a four-byte count of seconds since January 1, 2001. Physical retrieval succeeded without writing it.

A SwiftData transaction commits each decoded page with its next-entry cursor. Duplicate pages cannot advance the cursor. A short transfer, gap, or invalid frame reports the failing position or hex payload and allows a retry. The next sync clamps to the retained window. A regressing window, regressing elapsed time or changed reference starts a new local generation. A firmware reset presenting an identical clock and overlapping monotonic identifiers is intrinsically ambiguous.

Energy is a trapezoidal integral of consecutive power readings, clipped at local-calendar boundaries. Gaps longer than 15 minutes, missing power, and generation boundaries contribute no coverage. The app reports coverage along with estimated Wh. The standard cumulative imported-energy counter is a separate live kWh value. The dashboard subscribes to electrical power (0x0090), electrical energy (0x0091) and on/off (0x0006), and uses available Eve scalar values as fallbacks. Live readings never populate stored history.

## Local storage and diagnostics

The archive is under `~/Library/Application Support/local.socketinfo.diagnostics/Energy.store`. The app imports the initial diagnostic archive using Core Data’s persistent-store copy API. The fabric signer, IPK and SDK state share one login Keychain item. Updates from the original per-item diagnostic storage import already-authorized values silently. If needed, Settings can approve individual reads of the old CA identity and public root. The controller can then issue a local operational certificate for its existing fabric/node identity. Legacy Keychain entries are preserved.

Diagnostics reports firmware, endpoint/cluster inventories, subscription errors, request paths, Matter error domains/codes, status bytes, downloaded frames and timestamps. Local Network access, a reachable Thread border router, an open commissioning window and matching fabric credentials are separate prerequisites. A populated history chart can be viewed offline.

## Protocol sources

- The linked matter-history GitHub repository was unavailable during development. The published 1.0.7 decoder and 1.3.0 package provide the cluster definitions, status/entry layouts, request encoder and set-time encoder. [Published 1.0.7 source](https://unpkg.com/matter-history@1.0.7/build/history.js) · [Published 1.3.0 package](https://unpkg.com/matter-history@1.3.0/dist/module.js)
- The example accessory uses a simulated energy source. Its readings were excluded from physical validation. [matterbridge-eve-energy](https://github.com/Luligu/matterbridge-eve-energy)
- The controller example requests a starting entry and walks length-prefixed pages. [matterbridge 1.6.0 controller](https://unpkg.com/matterbridge@1.6.0/dist/matterbridgeController.js)
- The Python cluster definitions corroborate the vendor cluster and live scalar attributes. [python-matter-server](https://github.com/matter-js/python-matter-server/blob/main/matter_server/common/custom_clusters.py)
- Two unit-test buffers come from a public firmware 3.5.0 Matter diagnostic attachment. [Capture and context](https://github.com/home-assistant/core/issues/142747)
- The bundled commissioning roots are the PEM certificates from the connectedhomeip production DCL mirror at the pinned revision. [Production PAA roots](https://github.com/project-chip/connectedhomeip/tree/48896b3e39883a367f69971d324676a03bd2fb26/credentials/production/paa-root-certs)

## Socket connection recovery

A Mac can discover the socket through Bonjour while lacking an IPv6 route to it. If Wi-Fi or Ethernet has IPv4 and no active local IPv6 address, the app displays saved history and waits for IPv6 to return. Check local IPv6, VPN settings and the Thread border router. **Retry now** attempts a fresh Matter read immediately. After a routing error the app retries automatically while open, with up to one minute between attempts. Downloads resume from the last committed history cursor. This does not change the pairing, VPN or network settings.
