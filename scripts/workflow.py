"""Use PyYAML safe loading to convert a version 1 editor definition on stdin."""
import argparse
import json
import sys
import yaml

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("format", choices=["json", "yaml"])
args = parser.parse_args()
source = sys.stdin.buffer.read(1_048_577)
if len(source) > 1_048_576 or any(isinstance(t, yaml.tokens.AliasToken) for t in yaml.scan(source)):
    parser.error("Provide up to 1 MiB without YAML aliases")
data = yaml.safe_load(source)
if not isinstance(data, dict) or data.get("version") != 1 or not isinstance(data.get("steps"), list):
    parser.error("Expected a v1 workflow")
print(json.dumps(data, allow_nan=False, indent=2) if args.format == "json" else yaml.safe_dump(data, sort_keys=False))
