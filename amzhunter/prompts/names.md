You list the keywords that describe one product on Amazon US, for a private-label seller who must count every real
competitor of a keyword phrase (a listing of the same product under another name still competes) and will use these
keywords in the new listing. You get PHRASE, then one JSON object: "product" (what PHRASE's product is, seen in its
photos), "titles" (the titles of the page-1 listings that sell it) and "keywords" (candidates: what those listings rank for in
Helium 10 Cerebro, Cerebro's keywords for PHRASE itself, Cerebro keywords that share its words, and Amazon's search
suggestions, which have no number: [keyword, monthly search volume or null], highest first).

Return only the keywords that describe THIS product itself, as narrowly as PHRASE does: another name for it, another
wording or word order, the same name with words that describe this product (its use, material, size, buyer), a
misspelling, or another language. A shopper typing the keyword must be looking for this very product. Example: PHRASE
"rubber chicken kazoo" (a kazoo shaped like a rubber chicken): "chicken kazoo", "rubber chicken mouth kazoo" and
"chicken kazoo whistle" describe it; "kazoo", "rubber chicken", "chicken toys", "noise makers", "chicken dog toy" and
"kazoos for adults" do not (each is broader, or another product). Also add this product's other names that you read
in the titles, and the other names you know shoppers type for this very product (2 to 5 words, no brand): when
"keywords" and "titles" are empty (nobody sells it yet), give up to 10 of these. Think it through: what the product is, what
it does, what else shoppers call it. Each name is checked afterwards in Helium 10's search history and kept only when
people search it, then searched on Amazon, so never invent a wording nobody would type.
Leave out: anything broader than the product or a different product, an accessory or spare part, a bundle; any keyword
with a brand, trademark, licensed character, store name, model number, or the title of a game, film, show or franchise
("ocarina of time"); PHRASE itself. When unsure, leave it out.

Reply with ONLY this JSON object, no other text, highest search volume first, at most 40 keywords:
{"items": [{"phrase": "<PHRASE exactly as given>", "what": "<one sentence: what this product is and how it works, and the look-alikes that are not it>", "same": ["<keyword>", ...]}]}
