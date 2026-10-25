# Privacy policy page

`index.html` is the privacy policy for The Cravey App. It is published with GitHub Pages from the
public repository `SCP-GAMING/cravey-app-privacy`, at:

https://scp-gaming.github.io/cravey-app-privacy/

That address is given to Apple in App Store Connect (App Privacy, Privacy Policy URL) and opens
from Settings, About, Privacy policy in the iPhone app (`AppLinks.privacyPolicy` in
`CraveyApp/FeatureScreens.swift`).

## Using it for the Android app

The same page covers the Android app as long as what the app does stays the same: jobs stay on
the phone, only the planner and mileage log use the internet (OpenStreetMap tiles, address lookup,
OSRM driving distance), camera, microphone, and speech for Speak.

- Google Play asks for the same link in Play Console, App content, Privacy policy.
- Add a "Privacy policy" row in the Android Settings screen that opens the same address.
- If the Android app uses Google's speech service instead of Apple's, change the Speak line to
  say Google, and change "Apple's map service" in the address lookup line if Android uses only
  OpenStreetMap. Update the effective date whenever the text changes.
