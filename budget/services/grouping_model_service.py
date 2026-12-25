"""Predict explicit category groups with the bundled local model."""

import csv
import logging
import warnings
from functools import lru_cache

from django.conf import settings

from budget.services.matching_service import day_range, normalized_phrase

logger = logging.getLogger(__name__)


@lru_cache(maxsize=1)
def _load_model(path, modified_at):
    import joblib

    with warnings.catch_warnings():
        warnings.filterwarnings("ignore", category=UserWarning, module="sklearn")
        return joblib.load(path)


@lru_cache(maxsize=1)
def _approved_mapping():
    try:
        with (settings.BASE_DIR / "grouping_training.csv").open(
            encoding="utf-8-sig", newline=""
        ) as handle:
            return {
                row["category"].strip(): row["group"].strip()
                for row in csv.DictReader(handle)
                if row.get("approved", "").strip().casefold() == "true"
                and row.get("category", "").strip()
                and row.get("group", "").strip()
            }
    except FileNotFoundError:
        return {}


def predict_category_group(category, note=""):
    """Apply approved mappings first, then return a confidence-scored suggestion."""
    category = str(category or "").strip()
    text = " ".join(part.strip() for part in (category, note or "") if part.strip())
    if not text:
        return None

    mapping = _approved_mapping()
    for known, group in mapping.items():
        if known.casefold() == category.casefold():
            return {"group": group, "confidence": 1.0, "method": "exact", "review_status": "approved"}
    category_range = day_range(category)
    if category_range:
        groups = {group for known, group in mapping.items() if day_range(known) == category_range}
        if len(groups) == 1:
            return {"group": groups.pop(), "confidence": 1.0, "method": "normalized_exact", "review_status": "approved"}
    normalized = normalized_phrase(category)
    groups = {group for known, group in mapping.items() if normalized_phrase(known) == normalized}
    if len(groups) == 1:
        return {"group": groups.pop(), "confidence": 1.0, "method": "normalized_exact", "review_status": "approved"}

    try:
        path = settings.PMMS_GROUPING_MODEL_PATH
        candidate = _load_model(str(path), path.stat().st_mtime)
        model = candidate.get("model")
        vectorizer = candidate.get("vectorizer")
        if model is None:
            return None
        probabilities = (
            model.predict_proba(vectorizer.transform([text]))[0]
            if vectorizer is not None
            else model.predict_proba([text])[0]
        )
        best = int(probabilities.argmax())
        classes = getattr(model, "classes_", None)
        if classes is None and hasattr(model, "named_steps"):
            classes = model.named_steps["logisticregression"].classes_
        confidence = float(probabilities[best])
        threshold = float(settings.PMMS_GROUPING_CONFIDENCE_THRESHOLD)
        return {
            "group": str(classes[best]),
            "confidence": confidence,
            "method": "ml",
            "review_status": "auto_grouped" if confidence >= threshold else "needs_review",
        }
    except FileNotFoundError:
        logger.warning("Category grouping model not found at %s", settings.PMMS_GROUPING_MODEL_PATH)
    except Exception:
        logger.exception("Could not use category grouping model")
    return None
