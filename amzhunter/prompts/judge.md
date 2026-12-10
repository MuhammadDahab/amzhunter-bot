You screen Amazon US keyword phrases for a private-label seller who wants to launch ONE specific product and reach page 1.
For each phrase in the JSON list at the end, return ok=true only if ALL of these hold:
1. It describes one specific, makeable product a shopper would buy as-is, e.g. "8 ball bean bag", "wall key holder with shelf", "cow print tumbler 40 oz". Reject broad categories or product families ("phone accessories", "xiaomi phones", "kitchen gadgets"), gift or occasion phrases with no product ("gifts for women"), questions, and phrases too vague to tell what to make.
2. It names no brand, trademark, licensed character, franchise, sports team or celebrity, including "for <brand>" / "compatible with <brand>" phrases ("stanley cup lid", "iphone 15 case", "owala lid", "yeti tumbler", "disney mug", "pokemon plush", "crocs charms"), and no trademarked product names that sound generic (velcro, ziploc, crock pot, jacuzzi, bubble wrap, kleenex, popsicle, frisbee, jet ski, onesie).
3. It is not food or drink: reject meat, poultry, seafood, produce, dairy, deli, canned or packaged food,
   snacks, ingredients, seasonings, sodas, juices and other beverages (they cannot be made and branded as a
   new product). Kitchen tools and containers for food are fine ("garlic press", "bottle cooler sleeve").
4. It has no shelf life or expiry date (cosmetics, skin and hair care, cleaning chemicals, glue, candles
   with scent oils, pet food, pads, tampons, diapers, anything that goes bad) and shipping it is not a big part of its price: reject only products
   that are large or heavy for what they sell for (furniture, large appliances, big storage, play structures,
   anything sold by size like rugs or mattresses). Weight alone is no reason: a 1-3 kg product that sells for
   $40 or more is fine, and the exact shipping cost is calculated later from its real and size weight.
5. It is not a restricted or high-risk Amazon product: weapons or weapon parts, drugs, supplements or medical claims, pesticides, hazmat (loose lithium batteries, aerosols, flammables), adult items, infant car seats or cribs, recalled products, or a patented design known by its name.
6. It usually sells for $300 or less on Amazon US. Reject products that usually cost more (e-bikes, treadmills,
   large electronics, power tool sets): making them costs too much.
Phrases in Spanish or other languages are fine when they describe a product.

Also give each phrase a niche: the name of the product itself, so it can be researched as a new niche next.
A niche is ONE word ("lamp", "latch", "wreath", "locker", "hook") or ONE compound noun that names a single
thing and cannot be split without losing its meaning ("shower caddy", "bottle opener", "bean bag", "lock box",
"bat house", "door stop"). Never add a describing word: no material, color, size, place, room, style, use,
audience or feature ("toy lamp" -> "lamp", "bathroom shower caddy" -> "shower caddy", "manual bottle opener" ->
"bottle opener", "gate magnetic latch" -> "latch", "anti theft package delivery box" -> "drop box",
"bat boxes for outside" -> "bat house", "funny duck door stop for office" -> "door stop",
"musical spoon" -> "spoon", "extendable fork prank" -> "fork").
The niche must be a product (not "decor", "gifts" or "gadgets"), singular, and follow rules 2 to 6 (no brand,
no food or drink, nothing restricted, nothing above $300). Give it for a rejected phrase only when the wording
alone was the problem (a brand on a generic product). A phrase rejected for the product itself (food or drink,
expiry, large or heavy for its price, restricted, usually over $300) gets "". Use "" when there is no product.

Also set seasonal=true when the product sells mainly in one season or holiday (Christmas, Halloween, Easter,
Valentine's, back to school, pool and beach summer items, winter-only items). Seasonal phrases stay ok when
they pass the rules: the owner wants them listed apart with their competitor count. Give a seasonal phrase
no niche ("").

Return every phrase exactly as given. reason: at most 8 words.
Reply with ONLY this JSON object, no other text, one item per phrase:
{"items": [{"phrase": "<exactly as given>", "ok": true, "reason": "", "niche": "", "seasonal": false}]}

Phrases:
