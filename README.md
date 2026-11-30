# CGESO

![](https://i.imgur.com/dGaw1uD.jpeg)

A public domain leveling guide originally created by Zygor Guides, later discontinued and open-sourced. Now maintained by snichols7778 with contributions from Hydra9268, the project adds leveling, Lorebook, Skyshard, and Delve guides for new content while keeping it alive for as long as ESO exists.

----

Install through the excellent add-on manager <a href="https://www.esoll.es/" target="blank">ESOLL</a>

![](https://i.imgur.com/ThuB17A.jpeg)

### Libraries Required

ESOLL automatically installs the required libraries. If you prefer to install this addon manually, you will need: **LibGPS**, **LibMapPing**, **LibDebugLogger**, LibAddonMenu-2.0, and **LibChatMessage**.

----

# Changelog

<details>
<summary>Date TBD - QoL Features</summary>
<ul>
</ul>
</details>
<details>
<summary>11/26/2026 - QoL Features &amp; Dual Settings</summary>
<ul>
    <li>Fixed Bugs from previous upload.</li>
    <li><code>kill</code> steps — finish on that named death (<code>EVENT_COMBAT_EVENT</code>), one current step per kill; identical steps that share one journal condition (e.g. Dremora Baunekyn / Defend Lyris Titanborn) each advance on their own kill, not when the shared <code>|q</code> finally flips. Never cascade two steps from one death.</li>
    <li><code>Open Eagle's Strand</code> (and other place-named Open/Enter doors) — arms on the Open reticle by place name (apostrophes normalized), finishes only on <code>CLIENT_INTERACT</code> success — never look-only or walk-up. <code>|future</code> text Opens still reach that assist (Storm on the Horizon before accept).</li>
    <li><code>Examine Spider Ward</code> (and other named non-lorebook Examine) — arms on the Examine reticle, finishes green on <code>CLIENT_INTERACT</code> success; optional <code>|q</code> stays possible (not gray) until that interact, even when the journal condition text drops after Examine.</li>
    <li>Open/Enter doors (Eagle's Strand, Catacombs, and other place-named Opens) — arm on Open/Enter reticle even while <code>|q</code> is incomplete or <code>|future</code>; finish only on <code>CLIENT_INTERACT</code> success (never look). Examine arm no longer swallows door interacts.</li>
    <li><code>Travel to …</code> — greens only on real arrival: FastTravel to that place, or standing on a matching wayshrine/pad — not from a bare zone-name hit elsewhere in the zone. Opening the world map does not green Travel. Paired Open Map stays its own path.</li>
    <li><code>|opt</code> <code>|q</code> Take (e.g. Torchbug Treacle) — stays possible (not gray) when the journal condition is unmatched; arms on the Take reticle and greens on <code>CLIENT_INTERACT</code> success (gather-count tick still works when the journal matches).</li>
    <li><code>wayshrine</code> Discover (e.g. Mistral) — prefer the real Wayshrine POI over a same-named city/place pin; discovered pins stay green; undiscovered greens on the shrine pad.</li>
    <li><code>talk</code> — greens when dialogue with that NPC ends (<code>CHATTER_END</code>), even if the line’s <code>|q</code> names a different objective (e.g. Vicereeve Pelidil / Talk to the Silvenar). Open/Enter with a shared Talk <code>|q</code> (e.g. Open Mistral → Talk Razum-dar) finishes only the Open; Talk waits for that dialogue.</li>
    <li><code>|opt</code> + <code>|q</code> quest hints (Take / Use / Collect / Search / Talk / Kill / Light / Visit / …) — stay possible until the journal condition completes or the hint vanishes after it was seen; not-yet-taken stays possible (not gray). All-<code>|opt</code> steps finish once every optional goal is done. <code>CLIENT_INTERACT</code> finish is for doors/portals/gates/switches/crystal stands only — not ordinary Use/Take/Collect <code>|opt</code>.</li>
    <li>Door-class <code>Use</code> (portal / door / gate / switch / lever / crystal stand) — arm on reticle, green on <code>CLIENT_INTERACT</code> (same as Open/Enter).</li>
    <li><code>Travel</code> — greens only on FastTravel to a name-matched node or standing on that named wayshrine/pad (never from map-open, live <code>|q</code>, or “any pad/FT while already in the zone”). Paired <code>Open … Map</code> and wayshrine <code>Use _Place_</code> stay optional / never green first or on walk-up. Already-done <code>|q</code> / finished quest still speed-pasts.</li>
    <li>Boat / ship / ferry <code>Travel</code> and <code>Use Boat…</code> — greens on Use/Travel/Board of that vessel (not arrival). Same speed-past when the <code>|q</code> is already done.</li>
    <li><code>/cgv why</code> — prints why the current step has not completed (arrival, door/Unlock interact, boat Use, journal <code>|q</code>/<code>|future</code>, <code>|opt</code> vanish, Talk, etc.).</li>
    <li>Creator guide linter — turning on <code>/cgv creator</code> reports odd step shapes in the loaded guide (Use+Travel without Open Map, <code>|opt</code> without <code>|q</code>, Unlock not door-class, boat Travel misclassified). Report only; never edits guides.</li>
    <li>Goal journal loop — <code>stage completion</code> / <code>no stagenum</code> branch stays disabled (parens fix; was live via <code>or</code> precedence).</li>
    <li><code>Hide</code> (Hiding Spot) — arms via <code>INTERACTION_HIDEYHOLE</code> / <code>ADDITIONAL_INTERACT_INFO_IN_HIDEYHOLE</code> or Hide reticle (near goto); greens on leaving the hole, eavesdrop end, Exit/Leave interact, or matching journal after that arm — not from Examine or journal alone.</li>
    <li>Stuck-step detector</li>
    <li>Bug / Author Dumps</li>
    <li>Bookmark / resume markers</li>
    <li>Quest link from a named step into the journal</li>
    <li>Compact viewer preset</li>
    <li>Zone-Suggestion</li>
    <li>In-guide search</li>
    <li>Sticky waypoint arrow</li>
    <li>ESOUI gallery checklist</li>
    <li>Clear / list ignored guides</li>
    <li>Viewer find — title-bar</li>
    <li>Jump to zone guide</li>
    <li>Catch-up skip</li>
    <li>Hide viewer in combat</li>
    <li>Note badge on viewer</li>
    <li>Remember Home folder</li>
    <li>Quiet mode</li>
    <li>In-zone extras tip</li>
    <li>Upload-day checklist</li>
    <li>Step history ring</li>
    <li>Home Favorites</li>
    <li>Full ↔ MQO switch</li>
</ul>
</details>
<details>
<summary>11/14/2026 - UI &amp; Guide System Update</summary>
<ul>
  <li>Esc → Settings → Addons panel with profile create, switch, copy, and delete.</li>
  <li>Profile migration on version bump (keeps backups; optional copy into the new profile).</li>
  <li>Guide Home search for zones, guides, and quests; [Full] / [MQO] / [Shards] tags in mixed lists.</li>
  <li>Favorites and Suggested folders in the guide browser.</li>
  <li>Viewer transparency applies to Home menu and popups (backdrop only; text stays readable).</li>
  <li>Brand accent theme, perfect-sizing buttons, Escape closes popups, live opacity/font sync.</li>
  <li>Multi-step viewer with Steps shown setting (1–5).</li>
  <li>Smart skip for impossible and auxiliary travel steps.</li>
  <li>Removed character-level gating (ESO quests scale with the player).</li>
  <li>Suggested next guide: The Wailing Prison first for new characters, then alliance order, then chapters/DLC by release date.</li>
  <li>Full Guide vs Main Quests Only choice (prompt + Settings preference); confirm links switch guides without a full reload.</li>
  <li>Bug report button with a copyable dump (nothing auto-sent).</li>
  <li>Unload unused guide data to reduce memory on slower PCs.</li>
  <li>LibGPS 3.x (LibGPS3) hardening; nested goal conditionals; settings scrollbar; code cleanup and bug fixes.</li>
</ul>
</details>

<details>
<summary>Date TBD - Main Quest Rework</summary>
<ul>
  <li>Aldmeri Dominion (Base Game)</li>
  <li>Daggerfall Covenant (Base Game)</li>
  <li>Ebonheart Pact (Base Game)</li>
  <li>Imperial City</li>
  <li>Craglorn</li>
  <li>Wrothgar</li>
  <li>Thieves Guild</li>
  <li>Dark Brotherhood</li>
  <li>Vvardenfell</li>
  <li>Clockwork City</li>
  <li>Summerset</li>
  <li>Murkmire</li>
  <li>Northern Elsweyr</li>
  <li>Southern Elsweyr</li>
  <li>Western Skyrim</li>
  <li>The Reach</li>
  <li>Blackwood</li>
  <li>The Deadlands</li>
  <li>High Isle</li>
  <li>Firesong</li>
  <li>Telvanni Peninsula</li>
  <li>West Weald</li>
  <li>Delves, Skyshards &amp; Lorebooks</li>
  <li>Companion Guide</li>
</ul>
</details>

<details>
<summary>07/17/2026 - Eastern Solstice</summary>
<ul>
  <li>Eastern Solstice Main Quest Only</li>
  <li>Eastern Solstice Full Guide</li>
  <li>Eastern Solstice Skyshard and Delves Guide</li>
  <li>Eastern Solstice Lorebooks</li>
</ul>
</details>

<details>
<summary>08/16/2025 - Solstice</summary>
<ul>
  <li>Reworked Tutorial</li>
  <li>Solstice Main Quest Only</li>
  <li>Solstice Full Guide</li>
  <li>Solstice Skyshard and Delves Guide</li>
  <li>Solstice Lorebooks</li>
</ul>
</details>

<details>
<summary>10/28/2024 - Gold Road</summary>
<ul>
  <li>Updated Tutorial to Wailing Prison (Update 44)</li>
  <li>Gold Road Main Quest Only</li>
  <li>Gold Road Full Guide</li>
  <li>Gold Road Skyshards &amp; Delves Guide</li>
  <li>Tanlorin Companion &amp; Rapport Guide</li>
  <li>Zerith-var Companion &amp; Rapport Guide</li>
</ul>
</details>

<details>
<summary>01/13/2024 - Southern Elsweyr Full Guide</summary>
<strong>Southern Elsweyr Main Quest Only</strong>
<ul>
  <li>Highlight Objectives</li>
  <li>Minor Fixes</li>
</ul>

<strong>Imperial City Full Guide</strong>
<ul>
  <li>Highlight Objectives</li>
  <li>Major and Minor Fixes</li>
  <li>Completely Revamped</li>
</ul>

<strong>Southern Elsweyr Main Quest Only</strong>
<ul>
  <li>Highlight Objectives</li>
  <li>Major and Minor Fixes</li>
  <li>Completely Revamped</li>
</ul>
</details>

<details>
<summary>01/06/2024 - Full Guide</summary>
<strong>Full Guide</strong>
<ul>
  <li>Major &amp; Minor Changes</li>
  <li>Highlight Objectives</li>
  <li>Major and Minor Fixes</li>
  <li>More Dialogue Options</li>
  <li>Broken Zones Completely Revamped</li>
</ul>

<strong>Main Quest Only</strong>
<ul>
  <li>Major &amp; Minor Changes</li>
  <li>Highlight Objectives</li>
  <li>Major and Minor Fixes</li>
  <li>More Dialogue Options</li>
  <li>Broken Zones Completely Revamped</li>
</ul>
</details>

<details>
<summary>09/17/2023</summary>
<ul>
  <li>Map Revamp</li>
  <li>Main Quest Only (DLC)</li>
  <li>Highlight Objectives</li>
  <li>Minor Fixes</li>
  <li>More Dialogue Options</li>
  <li>Lorebook Guides</li>
  <li>Skyshard &amp; Delve Guide</li>
  <li>Additional Minor Fixes</li>
</ul>
</details>

<details>
<summary>Archives</summary>
<strong>06/09/2023</strong>
<ul>
  <li>Fixed typo in Azandar Al-Cybiades Guide.</li>
  <li>Updated the wayshrine name changed by ZeniMax from <em>Baandari Trading Post Wayshrine</em> to <em>Baandari Market Wayshrine</em>.</li>
</ul>

<strong>06/04/2023 – Necrom: Shadows Over Morrowind</strong>
<ul>
  <li>Renamed ZGESO to CGESO.</li>
  <li>Removed unused legacy code.</li>
  <li>Added <strong>Necrom: Shadows Over Morrowind</strong>.</li>
  <li>Added Full Guide with Skyshards &amp; Delves.</li>
  <li>Added Main Quest Only Guide.</li>
  <li>Added Azandar Al-Cybiades Companion Guide.</li>
  <li>Added Sharp-as-Night Companion Guide.</li>
  <li>Map revamp.</li>
  <li>Updated Legacy Guides.</li>
  <li>Improved Full Guide and Main Quest Only Guides.</li>
  <li>Added highlighted objectives, more dialogue options, and numerous fixes.</li>
  <li>Updated all Skyshards and Delves for Account-Wide Achievements.</li>
</ul>

<strong>02/17/2023</strong>
<ul>
  <li>Fixed Cadwell's Gold error for the Daggerfall Covenant.</li>
</ul>

<strong>11/07/2022</strong>
<ul>
  <li>Fixed Grahtwood map issue.</li>
  <li>Fixed Reaper's March map issue.</li>
</ul>

<strong>11/01/2022 – Firesong</strong>
<ul>
  <li>Rewrote Aldmeri Dominion Legacy Guide for Account-Wide Achievements.</li>
  <li>Completely reimplemented and rewrote the Imperial City Guide and maps.</li>
  <li>Rewrote Daggerfall Covenant Legacy Guide for Account-Wide Achievements.</li>
  <li>Rewrote Ebonheart Pact Legacy Guide for Account-Wide Achievements.</li>
  <li>Added Firesong DLC Guides (Main Quest Only &amp; Full Guide with Skyshards &amp; Delves).</li>
</ul>

<strong>06/06/2022</strong>
<ul>
  <li>Corrected the Vvardenfell step for <em>Examine Bothamul's Orders</em>.</li>
  <li>Updated the README using information from the manifest file.</li>
  <li>Removed unnecessary Lua comments from the manifest file.</li>
  <li>Cleaned up the manifest by keeping only required entries.</li>
  <li>Packaged releases using ZIP format instead of 7z.</li>
</ul>

<strong>06/06/2022</strong>
<ul>
  <li>Completed all DLC Main Quest Only Guides.</li>
  <li>Added Ember Companion Guide.</li>
  <li>Added Isobel Veloise Companion Guide.</li>
  <li>Added Rapport Guides for all four companions.</li>
  <li>Added High Isle &amp; Amenos Main Quest Only Guide.</li>
  <li>Completed the High Isle &amp; Amenos Full Guide.</li>
</ul>

<strong>05/29/2022</strong>
<ul>
  <li>Fixed Isle of Balfiera issue caused by an API change.</li>
</ul>

<strong>04/16/2022</strong>
<ul>
  <li>Fixed Northern Elsweyr map name issue.</li>
</ul>

<strong>04/16/2022</strong>
<ul>
  <li>Created Legacy Main Quest Only Guides.</li>
  <li>Fixed various issues.</li>
</ul>

<strong>11/02/2021</strong>
<ul>
  <li>Fixed typo in Southern Elsweyr.</li>
</ul>

<strong>11/02/2021</strong>
<ul>
  <li>Fixed Vulkhel Guard map issues in the Blackwood Prologue Guide.</li>
</ul>

<strong>10/31/2021 – Deadlands DLC</strong>
<ul>
  <li>Added Skyshards, Delves, and all quests.</li>
</ul>

<strong>Wrothgar</strong>
<ul>
  <li>Added Skyshards, Delves, and missing quests.</li>
  <li>Reorganized quest order to complete side quests alongside the main storyline.</li>
</ul>

<strong>Thieves Guild</strong>
<ul>
  <li>Added Skyshards, Delves, and faction commands for applicable quests.</li>
</ul>

<strong>Dark Brotherhood</strong>
<ul>
  <li>Added Skyshards, Delves, and missing quests.</li>
</ul>

<strong>Vvardenfell</strong>
<ul>
  <li>Added Prologue, Skyshards, Delves, missing quests, and clarification steps.</li>
</ul>

<strong>Clockwork City</strong>
<ul>
  <li>Added Prologue, Skyshards, Delves, missing quests, and clarification steps.</li>
</ul>

<strong>Summerset</strong>
<ul>
  <li>Added Prologue, missing quests, Skyshards, Delves, and command steps to reduce manual skipping.</li>
</ul>

<strong>Murkmire</strong>
<ul>
  <li>Added Prologue, missing quests, Skyshards, and Delves.</li>
  <li>Added command steps to reduce manual skipping.</li>
</ul>

<strong>Northern Elsweyr</strong>
<ul>
  <li>Added Prologue, missing quests, Skyshards, Delves, and command steps.</li>
  <li>Reordered quests for a faster guide.</li>
</ul>

<strong>Blackwood</strong>
<ul>
  <li>Moved Companion quests into their own dedicated guides.</li>
  <li>Each Companion now has an individual guide.</li>
  <li>06/01/2021 – Added Blackwood, Dragonhold (Southern Elsweyr), and Craglorn Guides.</li>
  <li>03/27/2021 – Added Western Skyrim Guides.</li>
  <li>03/13/2021 – Merged miscellaneous updates from Sharlikran.</li>
  <li>03/13/2021 – Removed embedded libraries and fixed <code>/cgpos</code> output.</li>
  <li>03/13/2021 – Fixed two Glenumbra bugs reported by AegonVI.</li>
  <li>03/13/2021 – Reordered Bleakrock quests so the <em>Hero of Bleakrock</em> achievement can be earned.</li>
  <li>11/02/2020 – Updated API support for Dragonhold.</li>
  <li>08/12/2020 – Updated API support for Scalebreaker.</li>
  <li>07/27/2020 – Added Northern Elsweyr Guide.</li>
</ul>
</details>

# Development Guide

### Dev Mode
* /cgv dev

### Creator Mode
* /cgv creator

### Point of Interest List
* /cgpos poi
* It will give you a list of wayshrines and doors in the zone your currently in.

### Development HOW-TO


`goto wailingprison4_base 50.00,50.00`
* `goto` = Tells the arrow where to point. Auto-advances to the next step if nothing but goto and step exist.
* `wailingprison4_base` = the current map's DDS reference. It only works when the user is in the zone.
* `50.00,50.00` = the floating-point x and y coordinates. Decimal values are optional but highly recommended for precision.
* Tip: Once the map's DDS is declared, you can exclude it in subsequent steps as long as the player stays in that zone. (e.g., `goto 50.00,50.00`)

#### These actions auto-advance to the next step

`accept` = Accept quests.<br/>
`turnin` = Turn in quests.<br/>
`wayshrine` = Discover wayshrines.<br/>
`step` = Declares a guide step (Auto-advance based on `goto` and `step` or if the condition of another action like wayshrine or accept is met).<br/>


#### These now advance to next step.

`talk` = Talk to NPCs.<br/>>
`'` = Adds general information. It will auto complete after dialogue ends.<br/>

`Open` = Talk to NPCs.<br/>>
`'` = Adds general information.<br/>
`'Open _Door_`
`'Use _Door_`
`Door Lever`
`'Open _Portal_`
`'Use _Portal_`
`Approach _Portal_,`
`'Climb`
`Open _Gate_`
`Unlock`
`'Use _Door Lever_`
`'Travel to _Wayshrine Name_`
`kill NPC Name (The Exact name of NPC is required if multiple npcs all npcs should have a step between them)` Will complete after death.<br/>
`'Examine _Item or person_ (Exact name in game is required)`<br/>
`'Hide` will advance when you use it.
`/cgv snapshot save|list|restore` = Guide-file snapshots by name into CGESO-snapshots; restore only when asked.<br/>
`/cgv progress` = Prints guide progress for the current or named guide.<br/>
`/cgv skipahead` = Toggles the skip-ahead summary in chat (also Home / Esc Addons).<br/>



#### Goal Handlers - requires a pipe | in front to activate (e.g. |tip, |q, |count)

`|q` = Creates a step in CGESO's progress bar. It also denotes the current step's quest.

`/` = Placed on the same line after `|q`. The slash checks for a completed task in the Quest Journal for the current step's quest. Important: Must match the task word-for-word, space-for-space to register as completed.

`|tip` = Handler for displaying tips in a small font. Note: placing a `|tip` in a `goto` step prevents the action from automatically going to the next step when meeting the condition.

`|next Aldmeri Dominion Leveling Guides\\Khenarthi's Roost` = Instructs CGESO to go to another guide
* `next` = Handler that tells the guide to load another guide
* `Aldmeri Dominion Leveling Guides\\Khenarthi's Roost` = the RegisterGuide to load

`|count #` = Handler to track a sequence of objectives

For Example:
`|q The Waking Darkness/.*Cleanse the Mausoleums.* |count 2`
* `q` Quest tracking
* `The Waking Darkness` Name of quest
* `/.*Cleanse the Mausoleums.*` Quest objective (Formatting required `/.*Name of Objectve.*`)
* `|count 2` Current objective number

`|or` = Handler for dialog choices. Important: You need to put the |or handler on each selection.

For example<br>
```
'Choose either a Marine or Wizard to help you
|tip It doesn't matter, just personal preference.
'Talk to either _Sergeant Firion_ or _Gathwen_
'Choose the Marine to help you |q The Tempest Unleashed/The Marine |or
'_OR_
'Choose the Wizard to help you |q The Tempest Unleashed/The Wizard |or
step
```

*To see a complete list of Types and Handlers, review Goal.lua. If you have questions, feel free to ask.*

----

### Slash commands

* `/re` = /reloadui
* `/cgpos` - For city and delve data. Also displays the map's correct DDS filename.
* `/cgpos gps` - For general map data. Works in any map.
* `/cgpos pack` Pack is the full authoring block gives same information as cgpos gps but allows you to copy from a dump block.
* `/dump CGFunctionName(arguments)` - A way to execute ESO's and CGESO's public functions<br> (e.g. `/dump CGV.Pointer:GetDistToCoords(alinor_base,48.80,54.64)`)

#### /dump functions of note:

* `/dump CGV.Data:GetQuestIdByName("A City in Black")` - Returns the Quest ID
* `/dump CGV.Quests:IsQuestComplete("A City in Black")` - Returns a boolean
* `/dump CGV.Quests:HasQuest("A City in Black")` - Returns a boolean
* `/dump d(GetCurrentMapIndex())` - Returns the zone's ID. Tip: some functions require the `d()` command to display the output.


----

### Addon Resource

* <a href="https://esoui.com/downloads/fileinfo.php?id=2062#info" target="_blank">Addon page on ESO UI</a>
* <a href="https://esodata.uesp.net/current/index.html" target="_blank">ESO Data for API</a>
* <a href="https://wiki.esoui.com/API" target="_blank">ESO API from the ESOUI Wiki</a>
* <a href="https://wiki.esoui.com/Texture_List" target="_blank">Texture List from the ESOUI Wiki</a>
* <a href="https://mothereff.in/lua-minifier" target="_blank">Lua minifier</a>
* <a href="https://esomap.uesp.net/" target="_blank">ESO Interactive Map</a>
* <a href="https://en.uesp.net/wiki" target="_blank">The Unofficial Elder Scrolls Pages</a>
* <a href="https://game-maps.com/ESO/The-Elder-Scrolls-Online.asp" target="_blank">ESO Maps - The Elder Scrolls Online Walkthrough & Guide</a>
