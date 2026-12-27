"""Compare normal blackout populations to the eleven C48 patrol counts."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools/qa_sim"))
from balance_sim import hunter_populations

population = hunter_populations()[2]["Normal"]
before = [4, 5, 5, 6, 6, 7, 7, 8, 8, 10, 10]
after = [counts[0] for counts in population.values()]
assert len(after) == 11 and all(a > b for a, b in zip(after, before)), after
assert 1.35 <= sum(after) / sum(before) <= 1.60, after
print("Blackout patrols", sum(before), "->", sum(after))
