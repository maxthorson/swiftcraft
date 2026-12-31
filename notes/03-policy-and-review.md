# Policy, licensing and App Review — working notes (2026-11-25)

Status: research only. **Nothing has been sent to Apple, Mojang or Microsoft.** All outreach waits for the user's approval.
Feedback obtained before submission is provisional.

## 1. Apple App Review Guidelines (read 2026-11-25; page reports "Last Updated" Oct 16 2026 — unconfirmed)

Verbatim (from developer.apple.com/app-store/review/guidelines):
- **2.5.2** apps may not "download, install, or execute code which introduces or changes features or functionality of the app, including other apps." (Educational-code exception does not fit us.)
- **4.7** "Apps may offer certain software that is not embedded in the binary, specifically HTML5 and JavaScript mini apps and mini games, streaming games, chatbots, and plug-ins. Additionally, retro game console and PC emulator apps can offer to download games."
- **4.7.1** such software must follow privacy rules (5.1), include filtering/reporting/blocking, and follow 3.1 for digital goods.
- **4.7.2** "Your app may not extend or expose native platform APIs or technologies to the software without prior permission from Apple."
- **4.7.3** no sharing data/privacy permissions with the software without explicit consent each time.
- **4.7.4** index of software + universal links. **4.7.5** age-rating identification and age restriction.
- **5.2.2** (summary-quality, re-verify): use of a third-party service must be specifically permitted by its terms; authorization on request.

Assessment of our design against these:
- We execute code that is not in the binary (the user's client JAR, Mojang's Java libraries) in a bundled interpreter. That is squarely the 2.5.2 question. The closest 4.7 category is "PC emulator apps can offer to download games": a JVM is a virtual machine, and the client JAR is the user's own copy of a PC game. It is not literally named, so this needs Apple's answer, not our reading.
- 4.7.2: our bundled natives (LWJGL, SDL3, MoltenVK/Vulkan→Metal, OpenAL/CoreAudio, input, file access) are native platform technology exposed to the Java software. This needs explicit prior permission.
- 4.7.4 (index + universal links) and 4.7.1 (reporting/blocking) were written for catalogues of many titles; for a single user-supplied title we should ask how they apply (multiplayer chat may trigger the reporting/blocking expectation).
- Mods (future) are a separate question per the handoff: third-party JARs from the internet are clearly "downloaded code"; ask separately.
- Precedent risk: a developer-forum thread (Apr 2026) reports 9+ rejections of an emulator app under 4.7 + 2.5.2.

## 2. Draft inquiry to App Review — DRAFT, NOT SENT (needs user approval and the paid developer account)

> Subject: Pre-submission question — Java virtual machine app that runs a user-supplied PC game (Minecraft: Java Edition)
>
> We are preparing an iPhone app and would like guidance before submitting.
>
> What the app does
> - Includes a Java virtual machine (OpenJDK, interpreter only). It generates no machine code at runtime, needs no JIT or private entitlements, and maps no writable+executable memory.
> - The user signs in with their Microsoft account; we check that the account owns Minecraft: Java Edition.
> - The user then imports their own official Minecraft Java client file (a JAR they obtained from the official launcher) via the Files picker. We verify it byte-for-byte against Mojang's published checksum. We do not ship, host or sell any Minecraft code or content.
> - The app downloads the Java libraries and game assets that version requires from Mojang's official servers, verifies each by checksum, and runs the game locally (singleplayer, local saves).
> - Native services exposed to the Java code: graphics (Vulkan translated to Metal via MoltenVK, embedded and signed), windowing/touch/keyboard/controller input via SDL, audio via CoreAudio, file access limited to the app container, and network access for Mojang/Microsoft services and multiplayer.
>
> Questions
> 1. Does this design qualify under Guideline 4.7 (as a PC-emulator-type app running a user-supplied game), given 2.5.2?
> 2. Under 4.7.2, what permission or evidence do you need for exposing the native services listed above to the Java software?
> 3. How do 4.7.1 (reporting/blocking) and 4.7.4 (index with universal links) apply when the app runs a single, user-supplied title?
> 4. Separately: a future version might let users add third-party Java mods. Is that ever acceptable, and under what conditions? (We would not ship this without a separate review.)
>
> We can provide a TestFlight build, a demo account and a technical write-up.

## 3. Mojang / Minecraft terms — PARTLY UNVERIFIED (minecraft.net timed out on two fetches)
From the EULA page as quoted by search results (re-read the primary pages before relying on any of this):
- The EULA allows distributing mods, but **not** modified versions of the game client or server. Our design distributes no Mojang code: the user imports their own unmodified JAR and we fetch Mojang's files from Mojang. This must be confirmed with the current EULA text.
- The EULA restricts commercial use of Mojang's content. **Charging for the app is a question to put to Mojang** (or a lawyer) even though the app contains no Mojang content.
- The Usage Guidelines govern names/logos ("for Minecraft"-style naming, no Minecraft name as the dominant title, no use of their logo as an app icon). The exact current wording is unverified (one third-party summary cites a July 2026 revision). Read `aka.ms/MCUsageGuidelines` before naming/listing.
- TODO (user's browser or a later fetch): read https://www.minecraft.net/en-us/eula and https://www.minecraft.net/en-us/usage-guidelines in full.

## 4. Microsoft / Minecraft sign-in for our own app identity
Sources: minecraft.wiki (community) + Microsoft Learn device-code doc (official, updated 2026-06-15). help.minecraft.net timed out.
- Chain: Microsoft OAuth (consumers tenant, scope `XboxLive.signin` + `offline_access` for a refresh token) → `user.auth.xboxlive.com/user/authenticate` → `xsts.auth.xboxlive.com/xsts/authorize` (RelyingParty `rp://api.minecraftservices.com/`) → `api.minecraftservices.com/authentication/login_with_xbox` → `GET /entitlements/mcstore` (ownership; Java = `product_minecraft`/`game_minecraft`, inferred) → `GET /minecraft/profile` (NOT_FOUND = no Java profile).
- **New Azure/Entra app IDs are blocked (HTTP 403) from api.minecraftservices.com until Mojang approves them** via the form at `https://aka.ms/mce-reviewappid` (per minecraft.wiki; Mojang's own article not yet read). **User action:** register an app in Entra (personal account is fine), then submit the review form — needs the user's identity/approval; do not submit without it. Turnaround unknown.
- Flow on iOS: authorization-code with PKCE via `ASWebAuthenticationSession` (public client, custom-scheme or universal-link redirect) is the natural iOS choice; device-code flow is a fallback. Unverified as Mojang's preference.
- Store the refresh token in the Keychain; never in Documents; redact access tokens in logs/launch args (handoff requirement).
- Until approval: the official demo mode lets us test rendering/gameplay paths; full-game acceptance stays pending.

## 5. Licences of what the app bundles (initial inventory)
| Component | Version | Licence | Ship? |
| --- | --- | --- | --- |
| OpenJDK (jdk27u) | 27 GA | GPLv2 + Classpath Exception | yes, with source offer/written notice |
| openjdk-mobile fork patches + build.sh | 3419b7a | **no licence file** | must clear with the author or re-derive from openjdk/mobile before distribution |
| Our JDK patch (static dlopen) | — | GPLv2+CPE (as the file it modifies) | yes, publish source |
| libffi | 3.8.1 | MIT | yes |
| LWJGL | 3.4.3 | BSD-3 | yes |
| SDL | 3.4.14 | zlib | yes |
| MoltenVK | 1.4.2 | Apache-2.0 | yes (NOTICE) |
| shaderc / glslang / SPIRV-Tools | v2026.3 | Apache-2.0 (glslang: mixed BSD/MIT/Apache) | yes (NOTICE) |
| SPIRV-Cross | vulkan-sdk-1.4.357.0 | Apache-2.0 | yes |
| FreeType | 2.15.0 | FTL (choose FTL) | yes, with FTL credit |
| OpenAL Soft | 1.25.2 | **LGPL-2.1** | decision needed: dynamic framework + relinking materials, or replace with a small CoreAudio backend for LWJGL's OpenAL API |
| Minecraft client/libraries/assets | 26.3 | Mojang EULA | **never shipped**: user imports the client; libraries/assets downloaded from Mojang on device |
