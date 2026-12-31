#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
checker="$repo_root/Scripts/check-validation-results.sh"

pull_request="false success skipped success success success success success skipped skipped success pull_request"
nightly="false success skipped success success success success skipped success success success schedule"
docs_only="true success success skipped skipped skipped skipped skipped skipped skipped skipped pull_request"
for results in "$pull_request" "$nightly" "${nightly/schedule/workflow_dispatch}" "$docs_only"; do
    read -r -a arguments <<<"$results"
    bash "$checker" "${arguments[@]}" >/dev/null
    # Any other result for any job must be rejected.
    for index in {1..10}; do
        for result in success failure cancelled skipped; do
            [[ "${arguments[index]}" == "$result" ]] && continue
            changed=("${arguments[@]}")
            changed[index]="$result"
            if bash "$checker" "${changed[@]}" >/dev/null 2>&1; then
                echo "Expected validation to reject: ${changed[*]}" >&2
                exit 1
            fi
        done
    done
    arguments[0]=invalid
    if bash "$checker" "${arguments[@]}" >/dev/null 2>&1; then
        echo "Expected validation to reject an unknown kind of change." >&2
        exit 1
    fi
done
if bash "$checker" false success skipped success success success >/dev/null 2>&1; then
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
iphone = jobs.fetch("ios").fetch("strategy")
unless iphone.dig("matrix", "include").map { |group| group["mode"] } == %w[ios-1 ios-2 ios-3 ios-rest] && iphone["fail-fast"] == false
  abort "ios: every group of iPhone tests must run, and report even when another fails"
end
{ "ios" => "${{ matrix.mode }}", "ipad" => "ipad", "tvos" => "tvos",
  "smoke" => "ios" }.each do |name, mode|
  job = jobs.fetch(name)
  steps = job.fetch("steps")
  unless name == "smoke" || (job["runs-on"] == "${{ needs.changes.outputs.ui_runner }}" &&
      job.dig("env", "DEVELOPER_DIR") == "${{ needs.changes.outputs.ui_developer_dir }}")
    abort "#{name}: runner and Xcode must come from the same UI test environment"
  end
  phases = %w[build prepare test privacy].map do |phase|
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
  uploads = steps.select { |step| step["uses"].to_s.start_with?("actions/upload-artifact@") }
  abort "#{name}: retain results after any phase failure" unless uploads.any? { |step| step["if"] == "failure()" }
end
mac = jobs.fetch("mac")
%w[build-for-testing test-app test-ui].each do |action|
  step = mac.fetch("steps").find { |item| item["run"] == "./Scripts/test-mac.sh #{action}" }
  abort "mac: missing #{action}" unless step
  abort "mac: #{action} must not skip or ignore failure" if step["if"] || step["continue-on-error"]
end
abort "mac: must run on every change to the app" unless
  mac["if"] == "needs.changes.outputs.docs_only == 'false'" && !mac["continue-on-error"]
%w[ipad server].each do |name|
  job = jobs.fetch(name)
  next if job["if"] == "needs.changes.outputs.docs_only == 'false' && github.event_name != 'pull_request'" &&
      !job["continue-on-error"]
  abort "#{name}: must run, and be able to fail, outside pull requests"
end
RUBY
echo "Validation result checks passed."
