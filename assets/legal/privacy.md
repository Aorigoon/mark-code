# Privacy Policy

*Effective 15 October 2026*

This policy explains what happens to your information when you use the Mark app for Android, made by **Aorigoon** ("we", "us").

**In short: you sign in to Mark with Google or GitHub, so we know your name, email and profile picture. Mark has no analytics or ads. Your chats, files, keys, servers and browser data stay on your phone. They leave it only when you, or the agent working for you, send them to a service you chose.**

## 1. Your Mark account
- **Sign-in.** Mark uses Google Firebase Authentication. When you choose **Continue with Google** or **Continue with GitHub**, Firebase receives your name, email address, profile picture and an account ID from Google or GitHub. We use them only to sign you in and to show your name in the app. We do not get your Google or GitHub password.
- **GitHub access.** If you sign in with GitHub, you also let Mark use your GitHub account (your profile, email and repositories) so the agent can create, push and deploy code for you. That GitHub token is stored encrypted on your phone only, and you can disconnect it in Accounts or revoke it on github.com.
- **Deleting your account.** Sign out in Settings, and email us to delete your Firebase account record. Firebase's handling of this data follows Google's privacy terms.

## 2. What stays on your phone
- **Chats, projects and files** you and the agent create, inside the app's private storage and Linux environment.
- **Secrets** (API keys, tokens, saved logins). These are encrypted with Android's secure storage and are given only to the commands and web forms that need them.
- **Browser data** (cookies and sign-ins in Mark's built-in browser).
- **Servers** you add (address, username) and the SSH key Mark creates for them. Passwords you type to add a server are used once and not saved.
- **Settings** such as your theme, provider and model choices.

Apart from your sign-in details, we do not receive or store any of this. Uninstalling Mark, or clearing its data, deletes it.

## 3. What is sent to others, and when
- **Your servers.** When the agent works on a server you added, the commands, files and code it needs are sent to that server over SSH.
- **Your AI provider.** When you chat, your messages, the files and command output the agent reads, and related context are sent to the AI provider you set up (for example OpenRouter, OpenAI, Anthropic, Google). Their privacy policy applies to that data.
- **Websites and services the agent uses.** When the agent opens a page, signs in to a site, calls an API or uses a connected account (for example GitHub or an MCP server), what is needed for that request is sent to that service.
- **Downloads.** On first start and on updates, Mark downloads the AI agent engine and Linux packages from their public sources (such as GitHub, npm and Ubuntu mirrors). These servers see your IP address, as with any download.
- **Icons.** To show a website's icon on a card, Mark may load it from a public icon service (DuckDuckGo or Google), which sees the site's domain and your IP address.
- **Voice input.** If you use the microphone, speech is turned into text by your phone's speech recognition service (often Google's), under that service's privacy terms.

We do not sell your information, and we do not use it for advertising.

## 4. Permissions
Mark asks only for what its features need: internet access; notifications (to tell you a task finished); the microphone (voice input, only when you tap it); storage access (so the agent can work with files you choose, including all-files access if you grant it); running in the foreground, at boot and on exact alarms (so long and scheduled tasks are not stopped); and installing apps (only when you open an APK the agent built). You can turn these off in Android settings.

## 5. Children
Mark is not meant for children under 13, and we do not knowingly collect information from them.

## 6. Security
Secrets are encrypted on the device and kept out of the AI's view where possible. No system is perfectly secure, so protect your phone with a screen lock and keep your keys private.

## 7. Your choices
You can delete chats, files and secrets in the app at any time, sign out of sites in the browser, disconnect accounts, or uninstall the app to remove everything. For data held by an AI provider or another service, use that service's own tools.

## 8. Changes
If this policy changes, the new version will be shown in the app with a new effective date.

## 9. Contact
Questions or requests about privacy: **contact@aorigoon.com**
