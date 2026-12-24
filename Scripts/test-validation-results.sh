#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
checker="$repo_root/Scripts/check-validation-results.sh"

bash "$checker" false success skipped success success success success success >/dev/null
bash "$checker" true success success skipped skipped skipped skipped skipped >/dev/null
for results in \
    "false failure skipped success success success success success" \
    "false success success success success success success success" \
    "false success skipped failure success success success success" \
    "false success skipped success cancelled success success success" \
    "false success skipped success success skipped success success" \
    "false success skipped success success success failure success" \
    "false success skipped success success success success failure" \
    "false success skipped success success success success skipped" \
    "true success failure skipped skipped skipped skipped skipped" \
    "true success skipped skipped skipped skipped skipped skipped" \
    "true success success failure skipped skipped skipped skipped" \
    "true success success skipped cancelled skipped skipped skipped" \
    "true success success skipped skipped success skipped skipped" \
    "true success success skipped skipped skipped failure skipped" \
    "true success success skipped skipped skipped skipped success" \
    "invalid success skipped success success success success success"; do
    read -r mode changes docs core ios_long ios_rest tvos release <<<"$results"
    if bash "$checker" "$mode" "$changes" "$docs" "$core" "$ios_long" "$ios_rest" "$tvos" "$release" >/dev/null 2>&1; then
        echo "Expected validation to reject: $results" >&2
        exit 1
    fi
done
if bash "$checker" false success skipped success success success success >/dev/null 2>&1; then
    echo "Expected validation to reject missing results." >&2
    exit 1
fi
ruby - "$repo_root/.github/workflows/validation.yml" <<'RUBY'
require "yaml"

jobs = YAML.load_file(ARGV.fetch(0)).fetch("jobs")
{ "ios_long" => "ios-long", "ios_rest" => "ios-rest", "tvos" => "tvos" }.each do |name, mode|
  job = jobs.fetch(name)
  steps = job.fetch("steps")
  phases = %w[prepare build test privacy].map do |phase|
    step = steps.find { |item| item["run"] == "./Scripts/validate.sh #{mode} #{phase}" }
    abort "#{name}: missing #{phase} validation step" unless step
    abort "#{name}: #{phase} must not skip or ignore failure" if step["if"] || step["continue-on-error"]
    step
  end
  paths = phases.map { |step| step.fetch("env", {}).fetch("CINEWISP_UI_DERIVED_DATA", "") }
  unless phases.map { |step| steps.index(step) }.each_cons(2).all? { |first, second| first < second } &&
      paths.uniq.length == 1 && paths.first.include?("runner.temp") &&
      !job.fetch("env", {}).fetch("CINEWISP_UI_DERIVED_DATA", "").include?("runner.")
    abort "#{name}: phases must run in order with shared job-local build output"
  end

  job_timeout = job.fetch("timeout-minutes")
  step_timeout = phases.fetch(2).fetch("timeout-minutes")
  unless job_timeout.is_a?(Integer) && step_timeout.is_a?(Integer) &&
      step_timeout.positive? && job_timeout - step_timeout >= 5
    abort "#{name}: validation must fail on timeout and leave at least five minutes for cleanup"
  end
  upload = steps.find { |step| step["uses"].to_s.start_with?("actions/upload-artifact@") }
  abort "#{name}: retain results after any phase failure" unless upload && upload["if"] == "failure()"
end
RUBY
echo "Validation result checks passed."
