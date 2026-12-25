"""Normalization helpers used by category grouping."""

import re
import unicodedata

STOP_WORDS = {
    "a", "an", "and", "at", "by", "for", "from", "in", "into", "of", "on",
    "or", "the", "to", "with", "buy", "bought", "purchase", "purchased",
    "new", "money", "payment", "paid", "pay", "spend", "spent",
}
SPELLING_VARIANTS = {
    "colour": "color", "colours": "color", "clothes": "clothing",
    "groceries": "grocery", "restaurants": "restaurant", "books": "book",
    "movies": "movie", "travelling": "travel", "traveling": "travel",
    "shoes": "shoe", "transporation": "transportation",
    "transpotation": "transportation", "transportations": "transportation",
}


def normalize_token(token):
    token = SPELLING_VARIANTS.get(token, token)
    if len(token) > 4 and token.endswith("ies"):
        return token[:-3] + "y"
    if len(token) > 3 and token.endswith("s") and not token.endswith(("ss", "us", "is")):
        return token[:-1]
    return token


def normalize_text(value):
    value = unicodedata.normalize("NFKC", str(value or "")).casefold()
    words, current = [], []
    for char in value:
        if char.isalnum() or unicodedata.category(char).startswith("M"):
            current.append(char)
        elif current:
            words.append("".join(current))
            current = []
    if current:
        words.append("".join(current))
    return " ".join(words)


def normalized_phrase(value):
    return " ".join(
        normalize_token(token) if not token.isdigit() else token
        for token in normalize_text(value).split()
        if token not in STOP_WORDS and (token.isdigit() or len(token) > 1)
    )


def day_range(value):
    normalized = normalize_text(value)
    match = re.search(r"\bdays?\s*(\d{1,2})\s*(?:to|through|\s+)\s*(\d{1,2})\b", normalized)
    if not match:
        match = re.search(r"\b(\d{1,2})\s*(?:to|through|\s+)\s*(\d{1,2})\b", normalized)
    return (int(match.group(1)), int(match.group(2))) if match else None
