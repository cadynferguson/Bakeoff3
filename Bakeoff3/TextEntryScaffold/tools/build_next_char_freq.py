#!/usr/bin/env python3
"""
Builds the next-character frequency tables used by TextEntryScaffold.pde.

Source: Peter Norvig's count_1w.txt -- the 333,333 most common English words
with their counts from the Google Web Trillion Word Corpus (~588 billion word
tokens). Every word occurrence is treated as "^word_" ('^' = start of word,
'_' = space), and we count which character follows every context of up to
MAX_CTX characters.

Outputs:
  data/next_char_freq.txt   one line per context, read by the sketch:
                            <context>\t<count a>\t<count b> ... <count z>\t<count _>
  tools/bigram_table.csv    human-readable: previous char -> ranked next chars (%)

Usage:  python3 tools/build_next_char_freq.py [path/to/count_1w.txt]
"""
import os, sys, urllib.request
from collections import defaultdict

URL = "https://norvig.com/ngrams/count_1w.txt"
ALPHABET = "abcdefghijklmnopqrstuvwxyz_"
MAX_CTX = 4             # longest context kept, e.g. "^the" or "tion"
MIN_CONTEXT_TOTAL = 2e6 # drop rare contexts (counts are in word tokens)

here = os.path.dirname(os.path.abspath(__file__))
root = os.path.dirname(here)

src = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "count_1w.txt")
if not os.path.exists(src):
    print("downloading", URL)
    urllib.request.urlretrieve(URL, src)

counts = defaultdict(lambda: [0] * len(ALPHABET))
idx = {c: i for i, c in enumerate(ALPHABET)}
tokens = 0
with open(src) as f:
    for line in f:
        word, n = line.split("\t")
        if not word.isalpha() or not word.isascii():
            continue
        if len(word) == 1 and word not in ("a", "i"):
            continue  # lone letters in web text are mostly initials/junk
        if not any(v in word for v in "aeiouy"):
            continue  # acronyms/spam with no vowels: www, xml, pdf, xxx...
        n = int(n)
        tokens += n
        s = "^" + word.lower() + "_"
        for i in range(1, len(s)):
            nxt = idx[s[i]]
            for k in range(0, MAX_CTX + 1):
                if i - k < 0:
                    break
                counts[s[i - k:i]][nxt] += n

kept = {c: v for c, v in counts.items() if sum(v) >= MIN_CONTEXT_TOTAL}
out = os.path.join(root, "data", "next_char_freq.txt")
with open(out, "w") as f:
    for ctx in sorted(kept, key=lambda c: (len(c), c)):
        f.write(ctx + "\t" + "\t".join(str(x) for x in kept[ctx]) + "\n")
print(f"{tokens:,} word tokens -> {len(kept):,} contexts written to {out}")

csv = os.path.join(here, "bigram_table.csv")
with open(csv, "w") as f:
    f.write("prev,next chars ranked by probability (%) -- '^' = start of word, '_' = space\n")
    for ctx in ["^"] + list("abcdefghijklmnopqrstuvwxyz"):
        v = counts[ctx]
        tot = sum(v)
        ranked = sorted(range(len(v)), key=lambda i: -v[i])
        f.write(ctx + "," + ",".join(f"{ALPHABET[i]}:{100*v[i]/tot:.2f}" for i in ranked if v[i]) + "\n")
print("bigram table written to", csv)
