# Growth, competitors and monetization

Status: draft, 2026-11-26. Complements the design docs (pillars, monetization plan `12-monetization.md`, roadmap `14-roadmap.md` in PR #1).

How to read this doc:
- **Fact** = from a source listed in [Sources](#sources), read on 2026-11-26.
- **Third-party** = from a blog or forum post, not from Roblox. Treat as community opinion.
- **(guess)** = our own estimate or judgment. Test it before relying on it.

Competitor numbers are a snapshot taken from Roblox's public APIs on 2026-11-26 around 01:30 UTC. Raw data: [`data/competitors-2026-11-26.csv`](data/competitors-2026-11-26.csv). Player counts change by the hour; re-pull before using them in a decision.

---

## 1. Summary: what to do

1. **Win on retention, not on ads.** Roblox's Home recommendations rank games by per-user behavior of players who arrive organically from "Recommended for You": play-through rate, early bounce (61 to 180 seconds), play days per user and playtime per user. Ads and influencers only get the game *considered*; they do not affect ranking (Fact, Discovery doc).
2. **Get a new player into a fun battle within 2 minutes.** The first-play bounce signal is measured at 61 to 180 seconds (Fact). A lobby wait or a long tutorial in that window directly hurts distribution.
3. **Position as "the fair HoI4 on Roblox".** Most big competitors with a visible store sell combat or speed advantages; Rise of Nations is the main exception (2x research, extra research slots, generals, 2x manpower). Free generals and a naval-supremacy rule are our headline, in the title art, description and every video (Fact for competitor catalogs, positioning is a guess).
4. **Apply to Roblox's "Standout Games" sort.** Roblox says strategy is "heavily underrepresented despite strong demand from older age groups" and it hand-picks novel games in that genre (Fact). A gritty HoI4-style map is exactly the "Wait, that's Roblox?" visual it asks for (guess).
5. **Plan for the Kids and Select gate.** A new game first runs only for age-checked users 16+, until it reaches 100 unique plays from highly engaged age-checked players within 60 days; the creator account also needs ID verification, 2FA and either a 2-month Premium/Plus subscription or a refundable 1,000 Robux fee (Fact). Set this up months before launch.
6. **Build community before the game is playable.** Discord plus short devlog videos on TikTok and YouTube Shorts, then closed alpha, open beta, soft launch, launch (Third-party consensus, see section 5).
7. **Monetize cosmetics, season pass, private servers and Creator Rewards.** Keep the rule in `12-monetization.md`: nothing sold changes the match. Section 7 adds competitor price benchmarks and the subscription terms that doc still listed as unchecked.

---

## 2. Competitor landscape

### 2.1 Snapshot (2026-11-26)

| Game | Creator | Released | Playing now | Visits | Like % | Server size | What they sell |
|---|---|---|---|---|---|---|---|
| Conquer The World WW2 | Marian_Dev | 2023-08 | 3,415 | 333.9M | 81.3 | 14 | 63 passes, 79 to 1,500 R$: skins, 2x research, 2x focus, extra research slot, generals (79 R$ each, 199 R$ packs) |
| [WW2] Rise of Nations | Hyperant | 2018-11 | 1,257 | 314.6M | 87.2 | 700 (as listed) | 29 passes, 250 R$ each: cosmetic unit skin packs only, plus a 26 R$ tip jar |
| Control Europe | Hidden Studio. | 2025-05 | 764 | 300.2M | 94.2 | 14 | 8 passes, 99 to 400 R$: skins, +1 upgrade slot, 2x upgrade speed, 2x political power |
| RoWorld [World PvP] | Torrey Pines | 2026-09 | 5,661 | 154.9M | 82.5 | 55 | No passes visible; revenue model not visible in public APIs |
| Countryball Conquest WW2 | strangefancypants | 2026-09 | 1,385 | 10.5M | 80.7 | 12 | 28 passes, 99 to 4,999 R$: 8 regional generals packs (99 R$ each), 2x research (499), 2x focus (299), multi-focus (399), research slot (300), VIP, skins |
| Country War RTS | Ultima Games Studio | 2026-04 | 261 | 35.6M | 81.7 | 10 | 18 passes: 2x money, 2x manpower, infinite political power, research slots |
| World at War | WaW Development | 2026-05 | 99 | 15.7M | 81.9 | 10 | 15 passes: 2x money, 2x unit spawn speed, infinite political power, research slots |
| WorldFront | Conquer The Land | 2026-09 | 256 | 12.8M | 72.3 | 100 | 12 passes, 99 to 999 R$ |

Not in the table but related: Countryball World (roleplay, 2,098 playing, 180M visits), RoEmpire Countryball Wars (released 2026-10, 60.1% like).

Peaks from RoWatcher (Third-party tracker; it lists Rise of Nations' peak as February 2026, so its history likely starts in 2026 and older games' peaks are understated (guess)): RoWorld 36K concurrent (October 2026), Countryball Conquest WW2 6K (October 2026), Country War RTS 3K (August 2026).

### 2.2 What the data says

- **The genre is growing, and new games can break out fast.** Three of the eight games above launched in September 2026. RoWorld reached about 155M visits and a 36K peak in roughly two months. Countryball Conquest WW2 peaked at 6K and is at about 1.4K now, so holding players after a launch spike is the hard part (Fact for numbers; interpretation is a guess).
- **Pay-for-power is the norm.** Five of the seven games with visible passes sell speed or combat advantages (WorldFront's catalog shows only a 99 R$ VIP pass with unclear effect). Rise of Nations is the exception (cosmetic only) and has stayed active since 2018 with an 87% like ratio. Control Europe has the best like ratio (94%) while selling speed-ups, so the data does not prove that pay-to-win hurts ratings. Our bet on fairness is a positioning choice, not something this data proves (guess).
- **Generals are a revenue line for competitors.** CBC sells 8 regional general packs at 99 R$; CTW sells named generals at 79 R$ and packs at 199 R$. Giving generals away free is a visible difference players can check in 10 seconds on our store page (guess).
- **Short rounds on small servers dominate.** Most servers hold 10 to 14 players; RoWorld (55) and WorldFront (100) go bigger. That matches the 8 to 16 player plan in `09-multiplayer.md`.
- **Constant updates, advertised in the title.** Titles carry the current update tag ("[PUPPETS]", "[Civil Wars]", "[UPD⚓]"). All of the larger games updated within the last two weeks. RoWatcher keeps a URL for each past CBC title: RELEASE, PvP, AIR UPDATE, MODERN UPDATE, now PUPPETS, all since its 2026-09-29 release (search results listing those URLs). Plan for an update every 2 to 3 weeks after launch (guess).
- **Map scope differs.** CBC and Control Europe are Europe-only; CTW, RoWorld and Rise of Nations are world maps. A Europe-first launch is normal.

### 2.3 Player complaints

**Gap:** I could not collect public complaint data. Reddit blocked automated access and no review aggregators cover these games. What we have:
- Tahsien's own experience with Countryball Conquest WW2: naval invasions ignore sea control and need micro, useful generals are bought, infantry too strong, motorized weak, tanks need mass and max research. Not independently verified.
- Like ratios: 72% to 94% for the main games, 54% to 60% for weaker ones.

**Action:** before alpha, spend an evening in each competitor's Discord and in-game chat, and log recurring complaints in `docs/ideas/`. Roblox itself recommends this (Fact, Recommended strategies doc).

### 2.4 Where we can beat them

| Competitor weakness (source) | Our answer | Where designed |
|---|---|---|
| Paid generals, paid research and focus speed (store catalogs, Fact) | All generals free; traits earned in play; nothing sold changes a match | `06-generals.md`, `12-monetization.md` |
| Naval invasions with no sea control (Tahsien) | Invasions need naval supremacy; one-order planned operation | `04-navy.md` |
| Infantry spam beats combined arms (Tahsien) | Motorized and armor have real roles from tech level 1 | `03-land-combat.md` |
| Countryball / cartoon look on most games (store pages) | Gritty HoI4-style war-room map with rails and supply, a look no listed competitor uses (guess) | `02-map-and-supply.md`, `11-art-audio-licensing.md` |
| Heavy micro (CTW advertises "deep troop micromanagement") | Fronts and arrows; micro optional | Pillars in README |

---

## 3. How Roblox discovery works (official)

Source: Roblox Discovery doc and Discovery FAQ.

**Two stages.** *Retrieval* picks candidate games using engagement, retention and monetization. Traffic from ads, curation, search, charts, friends, notifications and social media can *accelerate consideration*. *Ranking* then depends only on players who arrived organically from Recommended for You. Roblox states it does not count users acquired from ads, curation, friends, search or social media in the ranking stage.

**Ranking signals:**

| Priority | Signal | What it means for us (guess) |
|---|---|---|
| Most important | Play-through rate (plays per impression) | Thumbnail and title must sell the map look and the war in one glance |
| Most important | First-play bounce rate, 61 to 180 seconds (negative) | First battle inside 2 minutes; no lobby wait; no long tutorial |
| Most important | Play days per user (D1, D2-7, D8-28) | Daily reasons to return: season challenges, account XP, scheduled events |
| Most important | Playtime per user (capped at 60 min per user per day) | 30 to 90 minute matches already clear the cap; Blitz mode for short sessions |
| Important | Intentional co-play days (friends, invites, private servers) | Co-rule a nation with a friend; party queue; cheap private servers |
| Important | Qualified play sessions per user | Avoid accidental-click traffic from misleading thumbnails |
| Important | Spend days and Robux spent per user | Small, frequent cosmetic purchases and a season pass beat one big pack |

Other facts from the same docs:
- Signals are **averages per user**, so a small game with engaged players is not disadvantaged.
- A **custom thumbnail** is required to get Home recommendation impressions.
- Reduced exposure for: titles leading with giveaways, metadata that does not match gameplay, and games whose metadata or place files closely resemble existing games. Our own name and art matter.
- "Explore and expand": after an update, Roblox may test the game on new user groups and keep showing it if they engage.
- Seasonality: weekly peak usually on Saturday; summer, back-to-school and holiday cycles.
- Other surfaces: Standout Games (curated), Live Events, Sponsored, search (semantic search now supported), Discover charts, notifications.

**Contradicting third-party claim:** RoWatcher's launch guide says the algorithm "weights CCU-to-like ratio heavily in the first 24 to 48 hours". Roblox's own docs list no such signal. Follow the official list.

---

## 4. Launch requirements we must plan for

### 4.1 Kids and Select (all-ages reach)

Facts from the Kids and Select and Publishing docs:
- Account tiers: Roblox Kids (5 to 8), Roblox Select (9 to 15, and self-declared accounts until they are age-checked), Roblox (age-checked 16+).
- To reach under-16 players: account in good standing, ID verification (or facial age estimation under 18), 2-Step Verification, content rating of Minimal, Mild or Moderate, and either a Premium/Plus subscription held 2 consecutive months or a one-time refundable 1,000 Robux publishing fee (refunded if the game keeps 25 highly engaged players for 60 days without moderation).
- Evaluation: the game first runs only for age-checked 16+ users; it becomes eligible after 100 unique plays by highly engaged age-checked players within 60 days, plus a safety review. An expedited review costs a refundable 50,000 Robux.
- Ads Manager has a "Qualify for Kids and Select" campaign objective to reach that threshold faster.

What to do (guess):
- Publish the game under a **Roblox group** owned by one of us. The group owner must meet the verification requirements.
- The group owner starts Roblox Premium at least 2 months before public launch, or we budget the 1,000 R$ fee.
- Treat the first weeks as a 16+ launch. That suits the genre: Roblox describes strategy demand as coming from older age groups.

### 4.2 Content rating and sensitive content

- Content rating comes from a questionnaire; violence in a realistic world with realistic weapons is rated higher than fantastical violence (Fact, Content ratings doc).
- Target: **Moderate (9+)** or lower, so Select accounts can play. Keep violence abstract (map counters, small low-poly units, no blood) (guess).
- Community Standards prohibit content that "supports, glorifies, or promotes any terrorist or extremist organization or individual, their ideology, iconography" and content that recreates "real-world sensitive events", including "acts of mass violence" and "human or civil rights violations" (Fact). Keep the existing rule in `11-art-audio-licensing.md`: no Nazi symbols, no real propaganda, no depiction of atrocities. Fictional or neutral emblems (guess).

---

## 5. Growth channels

| Channel | What we know | How we use it |
|---|---|---|
| **Home recommendations** | Main organic source; ranked on organic per-user signals (Fact) | Everything in section 3 |
| **Standout Games** | Hand-curated; wants strategy, deep mechanics, distinctive visuals; recommends localization, a trailer, console and mobile support, events (Fact) | Apply once the open beta is stable. Prepare a trailer and localize to at least Spanish and Portuguese first (language choice is a guess) |
| **Sponsored ads (Ads Manager)** | 13+, verified email; Plays objective "can help your game get considered for Recommended For You"; ads do not affect Recommended ranking; daily or lifetime budget; up to 10 thumbnails per campaign; shown on Home and in search (Fact) | Use small campaigns to test thumbnails and to start the explore phase. One developer on DevForum reports starting with $100 per day for a week, and worse returns since late 2024 changes (Third-party) |
| **Share links** | Trackable links per channel; can pass `LaunchData` for in-game perks (Fact) | One link per creator and per platform; give a cosmetic for joining through a creator's link |
| **Creator Rewards, audience expansion** | 35% revenue share on the first $100 of qualifying purchases by new or lapsed users who join through our share link, direct link or name search and play 10+ minutes, if the game averages 100+ DAU for 60 days (Fact) | Off-platform marketing (TikTok, YouTube, Discord) can pay us back directly once we pass 100 DAU |
| **Experience events and update announcements** | Players opt in and get notified when an event starts or an update ships (Fact) | Weekly "historical scenario night" events; announce every update |
| **Experience notifications** | Creator-sent notifications for milestones and friend activity (Fact) | "Your match is ready", "Your general leveled up", "Your friend started a campaign" |
| **Discord** | Recommended by Roblox for learning what players want (Fact) | Main community; playtest sign-ups; bug reports; patch notes |
| **TikTok / YouTube Shorts devlogs** | "Day X of building my Roblox game" format; gameplay clips over polished trailers; 3 to 5 posts a week (Third-party, RoWatcher) | Post map timelapses, front-line breakthroughs, naval invasions. The HoI4 meme audience is a natural target (guess) |
| **YouTubers** | Small creators (1k to 10k subscribers) often cover games for free; codes for rewards help (Third-party, DevForum). Rough rates: micro 50k to 500k subs $100 to $500 or items; mid-tier $500 to $5,000 (Third-party, RoWatcher, unverified) | Target HoI4, countryball and Roblox strategy channels. Offer early access and a named in-game general portrait (cosmetic) |

---

## 6. Launch plan

Timeline maps to the phases in `14-roadmap.md`. Durations are guesses.

| When | Step | Exit gate |
|---|---|---|
| Now (Phase 0 to 1) | Pick the final name (search Roblox for duplicates first). Create the Roblox group. Open the Discord with #devlogs, #sneak-peeks, #suggestions, #bug-reports. Start posting the map prototype 2 to 3 times a week. | Name chosen; Discord open |
| Phase 2 to 3 | Monthly devlog video. Sign-up form for testers. Owner starts Premium (2-month requirement). Log competitor complaints. | 300+ Discord members (guess) |
| Phase 5 to 6: closed alpha | 50 to 200 Discord testers, invite-only server. Measure first-session length. | Most testers play 15+ minutes in their first session (Third-party target) |
| Open beta | Public but unpromoted, cosmetics shop off or minimal. Tune balance and onboarding. Run the content-rating questionnaire. | D1 retention 30%+ (Third-party target); first battle within 2 minutes for 80% of new players (guess) |
| Soft launch, 1 to 2 weeks | Public. Small sponsored campaigns to test 3 to 5 thumbnails. Stress-test servers. Fix mobile controls. | No server crashes; like ratio 75%+ (guess) |
| Launch week | Creator videos go live; Discord announcement; experience event for launch night; apply to Standout Games. | See section 6.2 |
| First 90 days | Update every 2 to 3 weeks with the update name in the title; weekly event; season 1 pass at week 4 (guess) | D7 and D30 trends stable or rising |

### 6.1 Launch timing

- **Fact:** Roblox usage peaks on Saturday each week and follows summer, back-to-school and holiday cycles.
- **Third-party:** RoWatcher recommends a Friday launch, 3 to 5 PM US Eastern, with creator videos out Friday morning, and avoiding exam periods (January, May).
- **Guess:** best windows are the start of the US summer break (mid to late June) or the winter holidays (mid-December). A launch near a major Roblox platform event brings more traffic but more competition.

### 6.2 Decision at 72 hours after launch (Third-party framework, RoWatcher)

- Push harder (more creators, ads) if D1 retention is above 25% and like ratio above 70%.
- Patch and hold if traffic falls but retention is acceptable.
- Pull back to beta if D1 is below 20% and like ratio below 60%.
- Do not spend more on marketing while retention is broken.

---

## 7. Monetization plan (additions to `12-monetization.md`)

`12-monetization.md` (PR #1) already sets the rule "nothing sold changes combat, production, research speed, generals' skills or match outcome" and drafts a catalog. This section adds verified terms and market benchmarks.

### 7.1 Revenue streams and verified terms

| Stream | Terms (Fact unless marked) | Use at launch? |
|---|---|---|
| Passes | Creator earns 70% of Robux spent on own passes; 10% affiliate fee for other creators' passes sold in our game | Yes: Commander's Pack, theme bundles |
| Developer products | Repeatable purchases | Yes: single skins, gifts, season premium track |
| Subscriptions | Monthly, auto-renew. Robux price: 49 R$ minimum, 70% payout, regional pricing always on. Local-currency price: $2.99, $4.99, $7.99, $9.99 or $14.99, 70% the first month then 100% after; needs ID or phone verification. Price changes once per 60 days; no mutually exclusive tiers | Later, once there is a steady DAU base and a monthly content drop (guess) |
| Private servers | Supported product type | Yes: friend-group campaigns are core to co-play signals |
| Creator Rewards, daily engagement | 5 Robux per day per Active Spender (spent $9.99+ in 60 days) who plays us 10+ minutes as one of their first 3 games that day | Automatic |
| Creator Rewards, audience expansion | See section 5 | Automatic once 100+ DAU |
| Immersive and rewarded-video ads | Available | No at launch (keeps the war-room look clean) (guess) |

**Paid random items:** if we ever sell crates or spins, we must show every outcome with numeric odds summing to 100%, and offer a non-random path for users in regions where `PolicyService` reports `ArePaidRandomItemsRestricted` (Fact). Recommendation: do not sell random items at all; it also fits the "fair" positioning (guess).

### 7.2 Price benchmarks from competitors

| Item type | Competitor prices (Fact) | Our draft (`12-monetization.md`) |
|---|---|---|
| Nation or faction skin pack | 99 R$ (CBC), 250 R$ (RoN), 299 to 599 R$ (CTW) | Unit skin 50 to 150 R$ |
| Premium skin tier | 249 to 1,000 R$ (CBC Sapphire to Gold), up to 4,999 R$ (CBC Astral); 1,000 to 1,500 R$ (CTW Gold, Ruby) | Commander's Pack 249 R$ |
| Generals | 79 R$ each, 199 R$ packs (CTW); 99 R$ packs (CBC) | Free. Portraits and uniforms only, 50 to 100 R$ |
| Speed-ups | 249 to 599 R$ (CBC, CTW, Control Europe) | Not sold |

Implication (guess): our cosmetic prices sit at or below the market, so there is room for a high-end prestige set (for example 999 R$ "Field Marshal" war room theme) for big spenders, which every competitor has.

### 7.3 Rough revenue model (all guesses)

For planning only; replace with real analytics after soft launch.

- Daily Robux ≈ DAU × payer share × Robux per payer per day × 70%, plus Creator Rewards.
- Creator Rewards daily engagement ≈ DAU × share of players who are Active Spenders × share for whom we are a top-3 game that day × 5 R$.
- Example at 1,000 DAU, assuming 30% Active Spenders and 50% top-3: about 750 R$ per day from Creator Rewards alone. Long matches help, because players who open us first in the day stay past 10 minutes.

### 7.4 Monetization rules that also help growth

- Shop only in the lobby and post-match screen (already in `12-monetization.md`), so the 61 to 180 second bounce window is never interrupted by a purchase prompt (guess).
- Market the fairness: "All generals free. Nothing in the shop wins battles." on the game page and in videos (guess).
- A starter cosmetic bundle for new players; Roblox recommends starter packs and a range of price points (Fact, Recommended strategies doc).

---

## 8. Metrics to track from day one

Roblox's recommended KPIs: D1, D7 and D30 retention, average playtime per user, conversion and ARPPU (Fact). Add these game-specific ones (guess):

| Metric | Why | Target (guess) |
|---|---|---|
| Time from join to first battle | First-play bounce window is 61 to 180 s | Under 2 minutes |
| Tutorial completion | Long tutorials kill retention (Third-party) | 70%+ |
| Match completion rate | Players quitting mid-match signals balance or snowball problems | 60%+ |
| Co-play share | Intentional co-play is a ranking signal | 30%+ of sessions with a friend |
| Unit mix per match | Checks the infantry-vs-motorized-vs-armor balance goal | No single type above 60% of army strength |
| Naval invasion success rate with vs without supremacy | Validates our headline fix | Near zero without supremacy |

Use Roblox Creator Analytics (Home Recommendations tab, retention, acquisition by source) and custom analytics events for the game-specific ones.

---

## 9. Risks

| Risk | Mitigation (guess) |
|---|---|
| Launch spike then decline (CBC went from 6K peak to about 1.4K) | Hold marketing until retention passes; regular updates; daily goals |
| Too complex for Roblox players | One-match learnability is a pillar; measure tutorial drop-off |
| Moderation of WW2 content | Neutral emblems; no atrocities; accurate content-rating answers |
| Competitors copy free generals or naval supremacy | Speed of updates and community trust; look and feel are harder to copy |
| Asset rights (HoI4, MD) | Follow `11-art-audio-licensing.md`; ship only assets with written permission or our own |
| Two part-time developers | Scope Europe-only WW2 at launch; data-driven era packs later |

---

## Sources

Read on 2026-11-26. Roblox Creator Hub pages were fetched as their Markdown versions (add `.md` to the URL).

Roblox official:
- Discovery: https://create.roblox.com/docs/discovery
- Discovery FAQ: https://create.roblox.com/docs/discovery-faq
- Recommended strategies: https://create.roblox.com/docs/get-started/strategies
- Standout Games: https://create.roblox.com/docs/creator-programs/standout-games
- Ads Manager: https://create.roblox.com/docs/production/promotion/ads-manager
- Share links: https://create.roblox.com/docs/production/promotion/share-links
- Experience events: https://create.roblox.com/docs/production/promotion/experience-events
- Creator Rewards: https://create.roblox.com/docs/creator-rewards
- Monetization overview: https://create.roblox.com/docs/monetize-experiences
- Subscriptions: https://create.roblox.com/docs/production/monetization/subscriptions
- Paid random items: https://create.roblox.com/docs/production/monetization/paid-random-items
- Retention analytics: https://create.roblox.com/docs/production/analytics/retention
- Kids and Select: https://create.roblox.com/docs/production/publishing/kids-and-select
- Publish games and places (fees): https://create.roblox.com/docs/production/publishing/publish-games-and-places
- Content ratings: https://create.roblox.com/docs/production/promotion/content-ratings
- Community Standards: https://about.roblox.com/community-standards

Roblox public APIs (competitor snapshot):
- Game details: https://games.roblox.com/v1/games?universeIds=10768553908,4983034985,918677693,10768172922,7685678300,10061100187,1954152886,10246872585,10768044367,10773490788,4713297335,3122201263
- Votes: https://games.roblox.com/v1/games/votes?universeIds= (same IDs)
- Passes per game: https://apis.roblox.com/game-passes/v1/universes/{universeId}/game-passes?passView=Full&pageSize=100
- Search used to find competitors: https://apis.roblox.com/search-api/omni-search?searchQuery=ww2%20strategy&pageType=all (and similar queries)

Third-party:
- RoWatcher, "How to Launch a Roblox Game in 2026: The Pre-Launch Playbook": https://rowatcher.com/news/how-to-launch-a-roblox-game-in-2026-the-pre-launch-playbook
- RoWatcher game pages (peaks): https://rowatcher.com/games/10768553908, https://rowatcher.com/games/10768172922, https://rowatcher.com/games/10061100187
- DevForum, "Game launch advertising cost": https://devforum.roblox.com/t/game-launch-advertising-cost/3667546
- DevForum, "How to Successfully Grow Your Game": https://devforum.roblox.com/t/how-to-successfully-grow-your-game-ft-senseideveloper-vikinglaw-promoting-and-advertising-your-game/2535279

Not covered: player complaint data from Reddit (blocked), private revenue of competitors (not public), developer-product catalogs (not public).
