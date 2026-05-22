#!/bin/bash
set -e

for file in data/pipelines/*.json; do
  basename=$(basename "$file" .json)
  echo "Processing $basename..."

  ./tools/pipeline_to_bco.pl "$file" > "generated/docs/bco/pipeline_templates/${basename}.json"
  ./tools/pipeline_to_lite.pl "$file" > "generated/wfl-lang/ergatis_lite/pipeline_templates/${basename}.lite"
done

echo "Done."
