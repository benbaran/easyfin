#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
checker="$repo_root/Scripts/check-validation-results.sh"

bash "$checker" false success skipped success success success success success success pull_request >/dev/null
bash "$checker" false success skipped success success success success success skipped schedule >/dev/null
bash "$checker" true success success skipped skipped skipped skipped skipped skipped pull_request >/dev/null
for results in \
    "false failure skipped success success success success success success pull_request" \
    "false success success success success success success success success pull_request" \
    "false success skipped failure success success success success success pull_request" \
    "false success skipped success cancelled success success success success pull_request" \
    "false success skipped success success skipped success success success pull_request" \
    "false success skipped success success success failure success success pull_request" \
    "false success skipped success success success success failure success pull_request" \
    "false success skipped success success success success skipped success pull_request" \
    "true success failure skipped skipped skipped skipped skipped skipped pull_request" \
    "true success skipped skipped skipped skipped skipped skipped skipped pull_request" \
    "true success success failure skipped skipped skipped skipped skipped pull_request" \
    "true success success skipped cancelled skipped skipped skipped skipped pull_request" \
    "true success success skipped skipped success skipped skipped skipped pull_request" \
    "true success success skipped skipped skipped failure skipped skipped pull_request" \
    "true success success skipped skipped skipped skipped success skipped pull_request" \
    "false success skipped success success success success success skipped pull_request" \
    "false success skipped success success success success success failure pull_request" \
    "false success skipped success success success success success failure schedule" \
    "true success success skipped skipped skipped skipped skipped success pull_request" \
    "invalid success skipped success success success success success success pull_request"; do
    read -r mode changes docs core ios_long ios_rest tvos release smoke event <<<"$results"
    if bash "$checker" "$mode" "$changes" "$docs" "$core" "$ios_long" "$ios_rest" "$tvos" "$release" "$smoke" "$event" >/dev/null 2>&1; then
        echo "Expected validation to reject: $results" >&2
        exit 1
    fi
done
if bash "$checker" false success skipped success success success success >/dev/null 2>&1; then
    echo "Expected validation to reject missing results." >&2
    exit 1
fi
environment="$repo_root/Scripts/ui-test-environment.sh"
for expected in "pull_request macos-15 16.4 18-5" \
    "schedule xcode-27 27.2 27-2" "workflow_dispatch xcode-27 27.2 27-2"; do
    read -r event runner xcode runtime <<<"$expected"
    if [[ "$(bash "$environment" "$event")" != "runner=$runner
developer_dir=/Applications/Xcode_$xcode.app/Contents/Developer
ios_runtime=com.apple.CoreSimulator.SimRuntime.iOS-$runtime
tvos_runtime=com.apple.CoreSimulator.SimRuntime.tvOS-$runtime" ]]; then
        echo "Unexpected UI test environment for $event." >&2
        exit 1
    fi
done
if bash "$environment" unknown >/dev/null 2>&1; then
    echo "Expected an unknown workflow event to be rejected." >&2
    exit 1
fi
ruby - "$repo_root/.github/workflows/validation.yml" <<'RUBY'
require "yaml"

workflow = YAML.load_file(ARGV.fetch(0))
jobs = workflow.fetch("jobs")
# YAML 1.1 parses the bare "on" key as true.
abort "Nightly validation must cover the release toolchain" unless workflow.fetch(true).key?("schedule")
abort "Merged code was already validated on its pull request" if workflow.fetch(true).key?("push")
abort "Pull requests must include an Xcode 27 smoke test" unless jobs.fetch("smoke")["runs-on"] == "xcode-27"
abort "Release archives must use the Xcode 27 runner" unless jobs.fetch("release")["runs-on"] == "xcode-27"
{ "ios_long" => "ios-long", "ios_rest" => "ios-rest", "tvos" => "tvos" }.each do |name, mode|
  job = jobs.fetch(name)
  steps = job.fetch("steps")
  unless job["runs-on"] == "${{ needs.changes.outputs.ui_runner }}" &&
      job.dig("env", "DEVELOPER_DIR") == "${{ needs.changes.outputs.ui_developer_dir }}"
    abort "#{name}: runner and Xcode must come from the same UI test environment"
  end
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
ipad = jobs.fetch("ios_long").fetch("steps").find { |step| step["run"].to_s.include?("./Scripts/validate.sh ipad") }
unless ipad && ipad["if"] == "github.event_name != 'pull_request'" && !ipad["continue-on-error"]
  abort "iPad-only UI tests must run, and be able to fail, outside pull requests"
end
RUBY
echo "Validation result checks passed."
