"""Check the editor schema against the same fixtures as the Swift decoder."""
import json
import sys
from pathlib import Path

from jsonschema import Draft202012Validator

schema = json.loads(Path("docs/schemas/environment-v1.schema.json").read_text())
Draft202012Validator.check_schema(schema)
local = Draft202012Validator(schema)
portable = local.evolve(schema=schema["$defs"]["portable"])

for case in json.loads(Path("Environments/tests/validation.json").read_text()):
    for validator, mode in [(local, "local"), (portable, "portable")]:
        if validator.is_valid(case["input"]) != case[mode]:
            sys.exit(f"{case['label']} failed in {mode} mode")

for path in sorted(Path("Environments").glob("*.json")):
    local.validate(json.loads(path.read_text()))
for filename in sys.argv[1:]:
    portable.validate(json.loads(Path(filename).read_text()))
print("Recipe schema, fixtures and supplied recipes passed.")
