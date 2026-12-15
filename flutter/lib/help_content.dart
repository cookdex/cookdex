/// All reader-facing help copy lives here. Update this when typical users need new guidance.
/// Google setup verified 2026-11-12; data-use terms 2026-12-04;
/// model availability 2026-11-22; prepaid billing terms 2026-12-13.
class HelpLink {
  const HelpLink(this.label, this.url);
  final String label;
  final String url;
}

class HelpSection {
  const HelpSection(
    this.id,
    this.title,
    this.paragraphs, {
    this.groups = const [],
    this.links = const [],
  });
  final String id;
  final String title;
  final List<String> paragraphs;
  final List<HelpGroup> groups;
  final List<HelpLink> links;
}

class HelpGroup {
  const HelpGroup(this.title, this.paragraphs, {this.links = const []});
  final String title;
  final List<String> paragraphs;
  final List<HelpLink> links;
}

const helpTitle = 'How cookdex works';
const helpIntroduction =
    'Your recipes, ready when you need them. Tap a section to learn more.';
const helpCopyAppInfo = 'Copy app info';
const helpAppInfoCopied = 'App info copied';
const helpAppInfoFailure = 'Could not copy app info. Please try again.';
const helpLinkFailure = 'Could not open the link. Please try again.';
const modelHelp = HelpSection(
  'models',
  'Choosing models and thinking',
  [
    'Each Smart feature has its own model and thinking settings in Settings > Smart features. The defaults work with a free Gemini key. For the best results, use a paid key with Gemini 4 Hydrogen.',
  ],
  groups: [
    HelpGroup('Models', [
      '• Gemini 3.5 Flash-Lite (the default): fastest and cheapest. Good at straightforward jobs, with shorter answers. The only model that stays usable on a free key.',
      '• Gemini 4 Hydrogen: the most capable. Better with photos, vague recipes and tricky questions. A little slower, and three to five times the cost of Flash-Lite per use.',
    ]),
    HelpGroup('Thinking', [
      'Thinking is how much the model works through a job before it answers. More thinking is slower and costs more, and is usually more careful.',
      '• Default thinking asks Gemini to use the model’s usual level. Reset to default, then Save, restores cookdex’s choices.',
      '• Minimal thinking: almost none. Fastest. Only Flash-Lite has it.',
      '• Low thinking: a quick look. Enough for copying a recipe.',
      '• Medium thinking: balanced. Good for chat.',
      '• High thinking: the most careful. Best for nutrition and for writing recipes.',
    ]),
    HelpGroup('Recommended with a paid key', [
      '• Recipe import: Gemini 4 Hydrogen, Low thinking. Importing is mostly careful copying, and Hydrogen reads photos and handwriting better. Watching a YouTube video always uses Gemini 3.8 Flash, whatever Recipe import is set to.',
      '• Nutrition estimates: Gemini 4 Hydrogen, High thinking. Hydrogen is better at guessing amounts a recipe leaves out, like how much meat is on a whole chicken.',
      '• Smart Create (Photo recognition, Recipe ideas and Full recipe): Gemini 4 Hydrogen, High thinking. Inventing a recipe that works, and spotting ingredients in a photo, gain the most from a smarter model and more thinking.',
      '• Sous Chef Chat: Gemini 4 Hydrogen, Medium thinking. In testing it answered as well as High, and faster.',
      '• Make it a recipe: Gemini 4 Hydrogen, High thinking. Rewriting a whole recipe precisely is worth the extra thinking.',
      'With a free key, keep the defaults: Gemini 3.5 Flash-Lite, with Low thinking for Recipe import and High thinking for everything else.',
    ]),
    HelpGroup('Free and paid keys', [
      "Both models work with a free key, but Google's free limits are tight. In testing, Hydrogen ran into them after a few requests, so you'd see Try again a lot. Flash-Lite stays usable.",
      "A paid key isn't a subscription: there's no monthly fee, and you pay only for what you use. To start, Google usually asks for a prepayment of at least \$5, and your use comes out of that credit. Unused credit expires after a year and usually can't be refunded. Rough costs per use (December 2026):",
      '• A Sous Chef reply: about 1 cent on Hydrogen, a third of a cent on Flash-Lite.',
      '• A nutrition estimate: about 3 cents on Hydrogen, 1 cent on Flash-Lite.',
      '• Importing from a long video costs the most.',
      'For most people that comes to a few dollars a month or less, even on Hydrogen. Prices are set by Google and can change: ai.google.dev/pricing.',
      "A paid key also gets much higher limits, and Google doesn't use what you send to improve its products. On a free key, it may, and people may review it.",
      'To make your key paid, set up billing for its project in Google AI Studio. The same key keeps working.',
      'You can also enter another Gemini model ID. cookdex is tested with the two listed models.',
    ]),
  ],
);
const dataHelpTitle = 'What’s kept and what’s sent';
const googleDataTerms = HelpLink(
  'Google’s Gemini API terms',
  'https://ai.google.dev/gemini-api/terms',
);
const dataHelp = HelpSection(
  'data',
  dataHelpTitle,
  [
    'cookdex collects no data for itself. There’s no account, advertising, analytics or tracking, and reading and cooking stay on your device. Here’s when cookdex uses a connection or makes a copy.',
    '• Smart Import with AI, Smart Create, Sous Chef, nutrition estimates and Test key contact Google’s Gemini. cookdex reads its own recipe files locally.',
    '• When you message Sous Chef, Gemini gets the recipe, including notes, source, tags and any nutrition in the recipe text. It also gets your scale, any active Cook step, kitchen notes, the conversation and up to four of the latest chat photos.',
    '• Make it a recipe sends Gemini the recipe and chat text, including scales and steps. It includes your choice of a new recipe or an update and any changes you picked. It leaves out the recipe’s nutrition fields. Photos and kitchen notes aren’t attached separately. The chat may still mention them.',
    '• Importing from a website or YouTube downloads the page from that site.',
    '• Sync sends recipe changes to your paired devices over an encrypted local connection.',
    '• Checking for updates asks GitHub for the latest version.',
    '• On Android 9 or later, backup can keep an encrypted copy in your Google account if backup is on and you have a screen lock.',
  ],
  groups: [
    HelpGroup('On your device', [
      'Your library holds your recipes, with their ingredients, tags, notes, sources and favorites. It also keeps your shopping list, aisles and the aisle you chose for each ingredient. Recipe history, conflicts, the previous save and snapshots help recover changes.',
      'cookdex also remembers your latest search, filters, sort order, reading places, appearance settings, spellings kept separate, Smart feature choices and update-check history. Pairing saves device names, IDs, local addresses, pairing keys and sync status.',
      'Editor drafts and Smart Import drafts started in cookdex can survive a restart, including pasted text, links and prepared photos. Android keeps full-size import photos temporarily. On Android 10 or later, Save photos to device puts copies in Pictures/cookdex when you save the recipe. Smart Create ideas and kitchen photos are kept for the current session.',
      'Sous Chef chats, photos and unsaved recipe reviews stay in memory until cookdex closes. Sync and backups leave out your kitchen notes and Sous Chef settings.',
      'Last Smart Import and Last Smart Create keep a record of the latest recorded AI work for each feature: the time, model, instructions, replies and checks. A reply can repeat your recipe or ingredients. The next recorded request for that feature replaces its record.',
      'Your library and drafts are ordinary files in cookdex’s storage. Android Keystore protects the saved Gemini key on Android, and Credential Manager on Windows. cookdex sends the key only to Google, over an encrypted connection.',
    ]),
    HelpGroup('What Smart Import sends', [
      '• Text: cookdex reads its own recipe files itself. Other text you paste or open goes to Gemini if you have a key. Without one, cookdex reads it on your device. Choosing Try Smart Import on a part cookdex couldn’t read sends just that part.',
      '• Websites: your device downloads the page, so the site sees the page address and your internet address. With Use AI for this link off, cookdex reads the built-in recipe details itself. Estimate nutrition can still send the recipe to Gemini if nutrition is missing. With Use AI for this link on, Gemini gets the final page address, the built-in recipe details and the page’s readable text, which can include writing outside the recipe.',
      '• Blocked websites: if a public recipe site blocks your device and Use AI for this link is on, cookdex sends the link to Google so Gemini can try opening the page itself.',
      '• Photos: Gemini gets copies of the photos you choose, resized as needed and saved as fresh JPEGs without location or camera details. Anything visible in a photo is still visible to Google.',
      '• YouTube: your device opens the video page. Gemini gets the title and whole description to look for a written recipe or a recipe link, plus the video address for a written recipe. For a linked recipe, cookdex downloads that page and sends its contents, its final address and the video title. To watch a confirmed public video, Gemini gets the video link, title, whole description and any confirmed ingredient lines. If cookdex can’t confirm the video is public and you choose Watch anyway, Gemini gets only the video link and watching instructions.',
      'When Gemini reads a written or photographed recipe, it also gets cookdex’s instructions and suggested tags, including your library’s tag names. Your saved recipes and shopping list are never attached.',
    ]),
    HelpGroup('What Smart Create sends', [
      '• Checking kitchen photos sends the prepared photos, the ingredients you typed and your staples.',
      '• Asking for ideas sends your confirmed ingredients, foods to use first, staples, foods to avoid, other preferences, mood, meal, effort, servings and, when you start with ingredients or photos, your item limit, plus earlier idea titles to avoid repeats.',
      '• Getting a recipe sends the chosen idea with its ingredients, servings, mood, foods to avoid, other preferences and your library’s tag names.',
      '• Each request also includes cookdex’s instructions and your model choices.',
      'Test key asks Gemini to reply “OK” using your Smart Import model. It sends no recipes, photos, drafts or tags. Saving or removing the key happens only on your device.',
    ]),
    HelpGroup('What nutrition estimates send', [
      'With Estimate nutrition on, cookdex can ask Gemini for missing nutrition during Smart Import review. After you save a Sous Chef recipe, the same switch lets cookdex fill in missing nutrition or update an AI estimate. Saving a Smart Create recipe or asking for an estimate can send a request even with the switch off.',
      'An estimate sends the recipe’s title, ingredients (including amounts, units, preparation notes and optional labels), servings and steps to Gemini, along with cookdex’s instructions, a common-food catalog and your nutrition model and thinking choices. It does not send the original photos, webpage, Source or Notes.',
      'The catalog contains food names and identifiers. USDA nutrient values stay in the app; Gemini matches foods and estimates amounts, and cookdex calculates matched contributions locally. Other foods use Gemini’s estimates.',
    ]),
    HelpGroup(
      'How Google uses what you send',
      [
        'cookdex asks Google not to store each request, but Google’s terms still apply.',
        '• Free tier: Google may use what you send and its replies to improve its products, and people may review them. Leave out anything personal or confidential.',
        '• Paid projects: Google says it doesn’t use your requests or its replies to improve its products. It may keep them temporarily for safety or legal purposes.',
        '• In the European Economic Area, Switzerland and the United Kingdom, the paid data-use terms apply even on the free tier.',
      ],
      links: [googleDataTerms],
    ),
    HelpGroup('Other connections and copies', [
      '• Sync exchanges recipe changes, favorites and deletions with your paired devices over an encrypted local connection. Finding devices uses device IDs on your network.',
      '• Check for updates asks GitHub for the latest release. GitHub sees your internet address and an update request. The version comparison happens on your device. Opening a source, help or download link takes you to that site in your browser or its associated app.',
      '• Share sends the recipe text or file to the app you choose. It can include notes, source and nutrition. Sharing a file makes a temporary local copy.',
      '• Save list as text exports shopping items, checkmarks, amounts and recipe names. Copy AI prompt copies only the instructions and suggested tags, and makes no AI request.',
      '• Snapshots and recipe ZIPs contain your recipes, favorites and aisle setup, without your Gemini key, pairings, drafts or shopping list. A readable cookbook is a text file. Anyone with these files can read them.',
      '• Android backup and direct phone transfer can copy your recipes, shopping list, aisles and everyday settings. They leave out your Gemini key, pairings, drafts, snapshots, Last Smart Import, Last Smart Create and import photos.',
    ]),
    HelpGroup('Removing your data', [
      '• Choose Clear draft in Smart Import, or Discard in the editor.',
      '• In Smart Import settings, open Last Smart Import and choose Clear record. Smart Create settings has the same for Last Smart Create.',
      '• In Sync settings, Forget device removes a pairing.',
      '• In Gemini key settings, Remove key deletes the saved key from this device.',
      'Deleting a recipe can leave earlier copies in history, snapshots, exports and backups. On Android, clear cookdex’s storage in Android Settings or uninstall it to remove its private data from that phone.',
      'On Windows, deleting the program folder leaves your library, settings and saved key behind. Close cookdex. In %LOCALAPPDATA%, open com.sylph.cookdex (com.sylph.cookdex.dev for cookdex dev) and delete its flutter-v1 folder. In Credential Manager > Windows Credentials, remove the matching entry ending in /flutter-v1/gemini.',
      'Windows keeps temporary shared recipe files in the cookdex-production-export folder under %TEMP% (cookdex-dev-export for cookdex dev). Delete these, exported files and saved photos separately. Copies you shared with other people or apps can still be there.',
    ]),
  ],
);

const helpSections = <HelpSection>[
  HelpSection('start', 'Getting started', [
    'cookdex keeps your recipe book on your own devices. There’s no account, and reading, cooking and editing work offline.',
    '1. Add your first recipe with Write a recipe, Smart Import or Smart Create. Smart Import can read a website, a YouTube video or text, and on Android it can also read recipe photos. Smart Create suggests dishes from what you have.',
    '2. For AI help importing recipes, suggesting dishes, answering cooking questions or estimating nutrition, add a Gemini key. See Your Gemini key.',
    '3. To keep the same recipe book on your other devices, pair them. See Syncing your devices.',
    'cookdex collects no data for itself, and there are no ads, analytics or tracking. Nothing leaves your device unless you use a feature that needs it, like Smart Import or sync, or have Android backup turned on. See What’s kept and what’s sent.',
  ]),
  HelpSection('adding', 'Adding and editing recipes', [
    'To edit a recipe, open it, tap the three-dot menu (⋮) and choose Edit. In wider Android layouts and on Windows, you can also tap the pencil.',
    'Long-press a recipe in your list for quick actions: Edit, Share, Add to list and Favorite. To delete several recipes, long-press one, choose Select, pick the others, then choose Delete. cookdex saves a snapshot first, in case you want them back.',
    'While editing:',
    '• Paste ingredients reads one ingredient per line and separates amounts, units, names and prep notes. Paste steps recognizes numbered or bulleted steps, paragraphs and plain lines. Choose Review, check the rows, then Apply to add them to your recipe.',
    '• Amounts can be whole numbers, fractions, decimals or ranges like 6–7. Mixed numbers like 1½, 1 1/2 and 1 and 1/2 all work. Tap to taste above the keyboard when there’s no exact amount.',
    '• For cans and jars, put the size in the unit, like 1 (16 oz) jar salsa. The size then shows everywhere, including your shopping list, and stays the same when you scale.',
    '• Makes can be servings or a yield, like 4 servings or 12 tortillas.',
    '• Group ingredients under headings like Sauce or Topping. Tap + Section, name it, then choose Add at end, or Choose spot to tap where the new section starts.',
    '• Hold a section’s drag handle to move the whole group. Hold an ingredient’s handle to move it into or out of a section.',
    '• In a section’s menu, Remove section moves its ingredients into the group above when there is one. Delete section deletes the heading and its ingredients.',
    '• Start a step with a short label and a colon, like “Make the sauce:”, and the label shows in bold when you read or cook.',
    '• Use Source to credit where a recipe came from, like a person, a cookbook or a website. A full web address starting with http or https opens when you tap it.',
    '• As you type, cookdex suggests ingredient names and tags you’ve used before. When you save, it may offer to match a new spelling to one you already use. Uncheck anything you want to keep as typed.',
  ]),
  HelpSection(
    'import',
    'Smart Import',
    [
      'Smart Import turns a website, YouTube video or pasted text into a recipe you check before saving. On Android it can also read up to 8 recipe photos. Without a Gemini key, it can read cookdex recipe files and the recipe details many websites include. Photos, videos and AI help need a key. See Your Gemini key.',
      'On Android, you can also share a page, text or photos from another app straight to cookdex.',
      'Always check the recipe against the original before saving. “AI guess” and “AI-written” mark the parts the AI estimated, filled in or rewrote.',
      'When you start in Smart Import, your link, text and photos stay as a draft, even after a restart, until you save the imported recipe or choose Clear draft.',
      'Smart Import keeps nutrition it can read from a website. With Estimate nutrition on, it uses one extra Gemini request when usable nutrition is missing. This also applies when Use AI for this link is off. You can turn Estimate nutrition off in Smart Import settings. The same switch controls automatic estimates for Sous Chef.',
    ],
    groups: [
      HelpGroup('Websites', [
        '• With Use AI for this link off, cookdex reads the recipe details built into the page. Turn it on for pages without them, or when the result looks incomplete.',
        '• If a public recipe site blocks cookdex and Use AI for this link is on, Gemini tries opening the page itself. If the link still won’t import, choose Paste text for a copied recipe. On Android, you can also choose Use photos for screenshots.',
      ]),
      HelpGroup('YouTube', [
        '• For a public YouTube video or Short, Gemini checks the title and whole description first. It can use a written recipe there or a recipe page linked in the description.',
        '• If those don’t give a full recipe, Gemini can watch videos up to 15 minutes long using a Google feature still in preview. If cookdex can’t confirm the length or whether the video is public, it offers Watch anyway. Check amounts marked AI guess.',
        '• For a longer video with enough written ingredients, Gemini can fill in missing directions, marked AI-written. Fill in missing amounts before saving.',
        '• Watching uses Gemini 3.8 Flash and may need a paid key. Changing the model in Smart Import settings doesn’t change video watching.',
      ]),
      HelpGroup('Photos', [
        '• Include every page of the recipe. Hold a thumbnail and drag it to put the pages in order.',
        '• On Android 10 or later, Save photos to device keeps copies in Pictures/cookdex when you save the recipe. A recipe named Grandma’s chili gives you Grandma’s chili - card 1.jpg, then Grandma’s chili - card 2.jpg for a second photo. To keep the full-size originals, save the recipe before restarting cookdex.',
      ]),
      HelpGroup('Text', [
        '• cookdex reads its own recipe files on your device. For other text, Gemini reads it if you have a key. Without one, cookdex tries to read it locally, which works best with neatly laid-out recipes.',
        '• To use another AI app instead, choose Copy AI prompt, give that app the prompt and your recipe, then paste its answer into Text.',
      ]),
      HelpGroup('Social apps', [
        'cookdex can’t import from TikTok, Instagram, Threads, Facebook, X, Reddit or Pinterest. Paste the recipe text or, on Android, use screenshots. In Pinterest, tap Visit to open the recipe site, then share that page to cookdex.',
      ]),
    ],
  ),
  HelpSection(
    'create',
    'Smart Create',
    [
      'Smart Create suggests dishes from what you have, what you’re in the mood for, or both. It needs a Gemini key.',
      '1. On What you have, list ingredients, add kitchen photos, or say what you’re in the mood for. Options sets the meal, effort and servings.',
      '2. With ingredients or photos, Check lets you review ingredients and staples, tap foods to use up first, and include uncertain finds. A mood on its own goes straight to ideas.',
      '3. With ingredients or photos, Get ideas shows what you can make now and what needs a few more ingredients. With a mood alone, it suggests varied home-cooked dishes for that mood, meal and effort, without limiting the shopping list.',
      '4. Get the recipe writes the full recipe. Check the amounts and times before saving. A note flags ingredient or amount changes cookdex finds when it compares the recipe with the idea.',
      '• Nutrition on an idea is a rough estimate per serving. It isn’t saved with the recipe. After Save, Smart Create makes a separate Gemini request using the recipe’s final amounts and adds the estimate when it is ready. The Estimate nutrition switch applies to Smart Import and Sous Chef. Suggested labels, like High protein, stay on the idea.',
      '• To aim for a calorie range, high protein or meal prep, say so in your mood or in Other preferences.',
      '• New ideas avoids repeating earlier titles. You can keep browsing ideas while a recipe is on its way.',
      '• You’ll need lists what you’d have to buy. To shop for an idea, get the recipe, save it, and add to your shopping list from there.',
      '• You can leave Smart Create and come back to your ideas during the same session. Changing your inputs or asking for new ideas can replace them.',
    ],
    groups: [
      HelpGroup('Smart Create settings', [
        '• Foods to avoid blocks ideas and recipes when cookdex recognizes a food you listed. For allergies, check the ingredients yourself. For example, pesto may contain nuts even if the recipe never mentions them.',
        '• Use Other preferences for guidance, like “no egg-heavy dishes”. Gemini tries to follow it, but cookdex doesn’t check the result against it.',
        '• Staples are things you always keep, like salt and oil. Smart Create and the shopping list use the same Staples list. They don’t count toward Items to buy per idea, which limits how many extra items an idea can need when you start with ingredients or photos.',
        '• Model and thinking lets you choose a model for each step. The default is Gemini 3.5 Flash-Lite with High thinking. Reset to default, then Save, restores it. If a model needs billing, Use Flash-Lite switches that step to the default and retries it.',
      ]),
    ],
  ),
  HelpSection(
    'smart',
    'Your Gemini key',
    [
      'Smart Import with AI, Smart Create, Sous Chef and nutrition estimates use your own Gemini API key from Google. A key is like a password that lets cookdex ask Google for help, so keep it private. Google requires users to be at least 18 and limits AI Studio and the API to professional or business development. Google requires paid services when an app using the API is offered in the European Economic Area, Switzerland or the UK.',
      '1. Open Google AI Studio with the button below and sign in with your Google account.',
      '2. Open API Keys and create a key, or copy the one that’s already there.',
      '3. In cookdex, open Settings > Smart features > Gemini key, paste the key and choose Save. Test key checks that it works.',
      'A free key works with Flash-Lite and Hydrogen, but free keys have usage limits and Hydrogen reaches them quickly. If you reach one, try again later. Watching YouTube videos may need a paid key. On a free Gemini key, Google may use what you send to improve its products, and people may review it. Paid keys aren’t used that way. See What’s kept and what’s sent for regional differences.',
      'Add the key on each device where you want AI help. It’s never included in backups, exports or sync.',
      'In Smart Import settings, Model and thinking chooses how Gemini reads text, websites and photos. The default is Gemini 3.5 Flash-Lite with Low thinking. YouTube’s written recipes use your selection too. Watching always uses Gemini 3.8 Flash. More thinking can take longer and use more of your quota.',
      'Each Smart feature lets you enter a custom model ID. If it can’t handle a request, choose a model that can. Reset to default, then Save, restores the default model and thinking. Android backup and phone transfer can restore Smart Import, Smart Create and nutrition settings. Sous Chef settings stay on this device. Recipe ZIPs and sync leave out all these settings.',
    ],
    links: [
      HelpLink('Open Google AI Studio', 'https://aistudio.google.com/apikey'),
      HelpLink(
        'Google’s key setup guide',
        'https://ai.google.dev/gemini-api/docs/api-key',
      ),
    ],
  ),
  modelHelp,
  HelpSection('finding', 'Finding recipes', [
    '• With several words, search shows recipes matching the most words first. It also handles accents, plurals, punctuation, common ingredient names and small typos.',
    '• Search in lets you choose which parts of a recipe to search. Reset restores the usual fields and keeps your search words and filters.',
    '• The view button switches between Cards and Compact, a simple one-column list.',
    '• Tap Recipes or the cookdex heading to jump to the top of your list. While you’re reading a recipe, the first tap on Recipes returns to the list where you were, and the second goes to the top.',
    '• cookdex remembers your place in the last two recipes you opened.',
  ]),
  HelpSection('cooking', 'Reading and cooking', [
    'On Android, phone-size screens stay in portrait. Larger screens can rotate.',
    'To make more or less, tap the 1× circle beside Ingredients and choose from 0.5× to 5× in half steps. Cook mode and Add to shopping list use the new amounts. Steps, times and temperatures stay as written, so adjust those yourself. Reopening the recipe sets it back to 1×.',
    'In Cook mode, tap each ingredient as you use it. On Android, the screen stays awake while you cook.',
    '• Tap a step to jump to it. If you scroll away, tap the step counter in the middle to bring the current step back into view.',
    '• Tap Cooking at the top to return to where you were reading. Reopen Cook to pick up at your step.',
    '• Your step and ingredient checks are remembered until you restart the app.',
    'Times in Cook mode steps, like 10 minutes, start a timer when you tap them. For a range like 25–30 minutes, the timer starts at 25 so you can check early, and offers the extra 5 when it rings. You can turn this off with Step timers in Settings.',
    '• Running timers sit above Back and Next. Tap one to pause it, add a minute or cancel it.',
    '• To time something else, tap + beside your timers, or Add a timer in the ⋮ menu.',
    '• On Android, a finished timer can ring with the screen off or cookdex closed. Allow notifications and exact alarms for cookdex. If either is off, timers only ring while cookdex is open. Restarting your phone clears running timers.',
    '• On Android, choose the timer sound and volume in Settings > Cook mode. Volume is relative to your phone’s alarm volume. Let go of the slider to hear it. Timers still ring on silent and follow Do Not Disturb’s alarm setting.',
    '• On Windows, timers ring while cookdex is open.',
  ]),
  HelpSection('sous-chef', 'Sous Chef', [
    'Choose Ask Sous Chef from a recipe’s menu to start with that recipe, the scale you’re viewing and, in Cook mode, your current step. Press and hold a recipe in your library and choose Ask Sous Chef to start at 1× with no step. It needs a saved Gemini key and Show Sous Chef turned on. Both are in Settings > Smart features > Sous Chef settings, along with your kitchen notes.',
    'Each message sends Gemini this recipe, your kitchen notes, the conversation and up to four recent photos, using your key. Make it a recipe sends the recipe and chat text, without attaching photos or kitchen notes separately. Nothing else from your library is sent, and cookdex doesn’t keep the chat.',
    'Make it a recipe lets you review a new recipe or an update in the editor. Nothing is saved until Save, and an update offers Undo. Leaving the chat keeps it until cookdex closes; New chat clears it.',
  ]),
  HelpSection('nutrition', 'Nutrition', [
    'Recipes can show calories, protein, carbs, fat, fiber and sodium per serving.',
    'New estimates need a Gemini key and an internet connection. You can enter or change numbers in Edit without either.',
    '• The label beside Nutrition says where the numbers came from: From site, AI estimate (Gemini and cookdex estimated them from the ingredients) or Entered manually.',
    '• Estimates use USDA data for matching foods and Gemini estimates for the rest. They are approximate, especially for oil, salt and portion sizes.',
    '• All listed ingredients count, including optional ones, except “to taste”. Amount ranges use their midpoint.',
    '• Gemini estimates how much of the brine, cooking water, frying oil or breading stays in the food.',
    '• Ingredients are treated as raw unless listed as cooked. Drained canned foods and dry rice or pasta use their stated form; prepared foods stay as sold. Cooking steps do not change a listed raw weight into a cooked weight.',
    '• Known contributions are kept even when another ingredient cannot be estimated. Missing amounts do not automatically count as zero.',
    '• Per serving stays the same when you scale a recipe. Whole recipe follows the scale. When you change Makes, cookdex updates per serving only if you enter a number.',
    '• Changing the ingredients marks the numbers as out of date. Edit them yourself or choose Review, Estimate or Re-estimate, depending on where the numbers came from.',
    '• Estimate nutrition in Smart Import settings controls automatic estimates during import and after you save a Sous Chef recipe. Each uses one extra Gemini request. The switch doesn’t affect Smart Create or estimates you ask for.',
    '• For recipes you already have, type the numbers in Edit, or tap Estimate. Leave a number blank if you don’t know it.',
    '• Nutrition syncs and is included in recipe ZIPs, snapshots and phone backups. Older versions skip nutrition in recipe ZIPs and recipe text files. Update all your devices to sync.',
    '• Reading and editing saved nutrition work offline. A dash means a value isn’t available; 0 means zero. If Makes is a yield like “1 loaf”, add Servings for nutrition in Edit to see per-serving numbers.',
  ]),
  HelpSection('shopping', 'Shopping list', [
    'In a recipe, choose Add to shopping list under its ingredients, or Add to list in its menu, then pick what you need.',
    '• Adding something that’s already on the list adds to its unchecked line, in familiar kitchen measures. If that line is checked off, the new amount gets its own line. Different package sizes and amounts like “to taste” stay on separate lines.',
    '• Staples start unticked when you pick ingredients to add. Tick one if you need it. Open Staples from the shopping list menu or Settings to change the list, or to put one you’ve run out of on your shopping list.',
    '• Recipes on this list, in the shopping list menu, lets you take off one recipe’s items. Review what will come off, get smaller or stay as it is before removing. Checked items, hand-typed or edited lines, and older lines stay. You can Undo the removal.',
    '• Common ingredients find their aisle automatically. Anything else goes to Other until you move it, and cookdex remembers where you put it.',
    '• After a pause, checked items move into Checked. Tap one there to put it back.',
    '• Long-press an item, or right-click it on Windows, to see its source recipes, edit it, move it to another category or delete it.',
    '• Hold the handle on an unchecked item and drag it to another spot or aisle. To reorder, add, rename or delete aisles, open the shopping list menu and choose Categories.',
    'Each device keeps its own shopping list and Staples. On Android, turn on Keep shopping screen awake in Settings to keep the list in view.',
  ]),
  HelpSection('sharing', 'Sharing recipes', [
    'When you share a recipe from its menu:',
    '• Use Recipe file to send a cookdex recipe that someone can import.',
    '• Plain text gives you a readable recipe to send in a message or paste anywhere. It can include a line of nutrition information.',
    'To share several at once, long-press a recipe, choose Select, pick the others, then choose Share.',
    'Plain text uses the recipe’s saved amounts, even if you changed the multiplier while cooking. Tags, favorites, photos and cook history aren’t included. Use Recipe file to keep the recipe’s saved details for another cookdex user.',
    'To add a cookdex recipe file someone sent you, choose Open .txt file on Smart Import’s Text tab, or paste the file’s contents there. No AI is needed for recipe files. If the file has several recipes, you’ll get a checklist, and recipes you already have start unchecked. A recipe sent as plain text can be pasted into Smart Import’s Text tab like any other recipe.',
  ]),
  HelpSection('sync', 'Syncing your devices', [
    'Sync keeps the same recipe book on your own devices, directly over your home Wi-Fi, without an account or a cloud service.',
    '1. On one device, open Settings > Sync settings > Add a device and choose Invite a device.',
    '2. On the other device, do the same but choose Join a device, then scan the QR code (Android) or paste the invitation. Each invitation works once and expires after ten minutes, so keep it private.',
    'To sync, both devices need cookdex open on the same Wi-Fi. On Android, keep it on screen. On Windows, it can be minimized.',
    'Sync shares recipes, favorites and deletions. Each device keeps its own shopping list, drafts, AI settings and Gemini key.',
    'Only pair your own devices: edits and deletions reach every paired device. To give recipes to someone else, use Share.',
    'What the sync status means:',
    '• Not synced: changes are waiting. Open cookdex on both devices on the same Wi-Fi.',
    '• Sync conflict: a recipe changed differently on two devices. Tap the status to choose what to keep.',
    '• Update needed: one of your devices needs a newer cookdex. Update all of them; they stay paired.',
    '• Sync failure: open Sync settings to see what’s wrong.',
    '• Sync off: sync is turned off, or no devices are paired.',
    'If the status says Pairing unfinished, try Sync now, or pair again with a fresh invitation. To unpair a device, use Forget device in Sync settings.',
  ]),
  HelpSection('backups', 'Backups and moving phones', [
    'A recipe ZIP kept somewhere safe, like your computer or cloud storage, is your surest backup.',
    '• Recipe ZIP: in Settings > Backup & restore, Download recipe ZIP saves your recipes, favorites and aisles, and Restore recipe ZIP brings them back. Your Gemini key, pairings and shopping list aren’t included.',
    '• Snapshots: while cookdex is open, it saves a copy once a day when something has changed, keeping about a week of daily copies and a month of weekly ones. Find them in Settings > Backup & restore > Snapshots. Restoring a snapshot adds missing recipes and can update a recipe if the copy in the snapshot is newer. It never deletes a recipe. Snapshots stay with this device’s cookdex data.',
    '• Readable cookbook: Save readable cookbook makes a copy you can read outside cookdex.',
    '• Android backup: on Android 9 or later, with backup on and a screen lock set, your Google account can keep an encrypted copy of your recipes, shopping list, Staples, aisles and everyday settings. Your Gemini key, pairings, drafts and snapshots are left out.',
    '• An older version of cookdex may not restore an Android backup made by a newer one. It may also drop newer details, like nutrition, from recipe files it opens and exports again.',
    'Moving to a new phone:',
    '1. On your old phone, download a recipe ZIP and keep it somewhere you can reach.',
    '2. After Android setup, install cookdex from GitHub. Android’s standard transfer skips apps installed outside Google Play.',
    '3. Open cookdex and check your library. If it’s empty, choose Restore a backup and select your recipe ZIP, or pair with a device that has your recipes. Neither fallback brings over your active shopping list.',
    '4. If you use Gemini, add your key on the new phone. Pair it with any remaining devices you want to sync.',
    'Sync isn’t a backup. If you delete a recipe on one device, it’s deleted on all of them.',
    'If cookdex ever says some recipes can’t be read, choose Review options on the Recipes screen, and try restoring a recent backup before discarding anything.',
  ]),
  HelpSection('library', 'Ingredients and tags', [
    'Open Settings > Library to see your ingredients and tags and which recipes use them.',
    '• Rename an ingredient or tag, or merge it into another spelling. Recipe amounts and other details stay as written. Remove tag removes the tag, not the recipes.',
    '• Possible duplicates lists similar spellings to review. Choose which spelling to keep before merging, or choose Keep separate. Kept separate > Show again brings a group back on this device.',
    '• On the Tags tab, New tag asks for a name and the recipes to add it to. Open an existing tag and choose Add to recipes to use it on more. You can also select recipes in your list and choose Add tag.',
    '• In the recipe picker, search and Favorites narrow the list. Select all selects every matching recipe that still needs the tag, including ones off screen. Recipes that already have it stay checked and locked.',
    '• Renaming, merging and adding or removing tags offer Undo for the whole change. cookdex saves a snapshot first.',
  ]),
  HelpSection('appearance', 'Appearance and settings', [
    '• Wallpaper colors: on Android 12 or later, cookdex can match its colors to your wallpaper.',
    '• In Settings > Appearance > Recipe text size, choose Default, Large or Extra large for reading recipes and cooking.',
    '• Updates: in Settings > About, check for updates or turn on daily checks, then open the release page to download a new version. cookdex never installs updates by itself.',
    '• Share cookdex opens the Android share sheet with the download link, or copies it on Windows.',
  ]),
  dataHelp,
  HelpSection('limits', 'Coming later', [
    '• Section headings for steps',
    '• Syncing in the background on Android. For now, keep cookdex on screen while it syncs.',
  ]),
  HelpSection(
    'feedback',
    'Problems and feedback',
    [
      'If something looks wrong, take a screenshot and write a short note about what you were doing and what you expected. Tap Copy app info below and paste it into your message; it shows your app version and device.',
      'Send it to the person who gave you cookdex, or report it on GitHub. Check the screenshot for anything private first, and never send your Gemini key or a pairing invitation.',
    ],
    links: [
      HelpLink(
        'Report a problem on GitHub',
        'https://github.com/cookdex/cookdex/issues',
      ),
    ],
  ),
];
