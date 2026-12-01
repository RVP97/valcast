# Provisioning Profiles

Commit the Developer ID provisioning profiles for Valcast here (profiles contain no private keys):

- `Valcast_Developer_ID.provisionprofile` — Developer ID profile for `com.rovapin.valcast` (with iCloud/CloudKit `iCloud.com.rovapin.valcast` + Push)
- `Valcast_Beta_Developer_ID.provisionprofile` — optional, for beta releases (`com.rovapin.valcast.beta`)

Both `Scripts/release.sh` and `.github/workflows/release.yml` install the channel's profile via `Scripts/install-provisioning-profile.sh`.
