# PlantGuard web dashboard: QR login

The web dashboard signs in by scanning a QR code with the PlantGuard app,
like WhatsApp Web. No password is typed on the website.

## Flow

1. **Website opens** and signs in to Firebase **anonymously**
   (`signInAnonymously()`). It now has its own uid, `webUid`.
2. **Website shows a QR code** containing the text:

   ```
   plantguard-link:<webUid>
   ```

   (A URL with `?link=<webUid>` is also accepted by the app.)
3. **Website listens** on `webLinks/<webUid>` in the Realtime Database.
4. **User scans** in the app: *Settings → Link web dashboard*.
   The app writes:

   ```json
   webLinks/<webUid> = {
     "owner":    "<app user's uid>",
     "deviceId": "PG-F4EE",
     "email":    "user@example.com",
     "linkedAt": 1764345600000
   }
   ```

5. **Website sees the node appear**, reads `deviceId`, and opens the
   dashboard on:
   - `devices/<deviceId>/state`: live readings (moisture, temperature,
     humidity, water, battery, pumpOn, updatedAt in seconds)
   - `devices/<deviceId>/history`: one entry every 15 min
     (`t` in seconds, `moisture`, `temperature`, `humidity`, `light`)
6. **Log out on the web:** delete `webLinks/<webUid>` and sign out.

## Database rules (published 2026-11-29)

These are live in the Firebase console. The `webLinks` block and the extra
"linked browser" part of `devices/$deviceId/.read` were added; everything
else is unchanged.

```json
"devices": {
  "$deviceId": {
    ".read": "auth != null && (data.child('owner').val() === auth.uid || data.child('writer').val() === auth.uid || root.child('webLinks').child(auth.uid).child('deviceId').val() === $deviceId)",
    ...
  }
},
"webLinks": {
  "$webUid": {
    ".read": "auth != null && (auth.uid === $webUid || data.child('owner').val() === auth.uid)",
    ".write": "auth != null && ((auth.uid === $webUid && !newData.exists()) || data.child('owner').val() === auth.uid || (!data.exists() && newData.child('owner').val() === auth.uid && root.child('devices').child(newData.child('deviceId').val()).child('owner').val() === auth.uid))"
  }
}
```

Only the board's owner can create a link, and only for their own board. A
browser can delete its own link (Log Out).

Authorized domains (Authentication > Settings): `localhost`, `127.0.0.1`
(VS Code Live Server) and `mcabarlo.github.io` (GitHub Pages).
