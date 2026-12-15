#!/usr/bin/env bash
# Check the GitHub workflows without GitHub:
#
#   - every file is valid YAML with jobs and steps;
#   - every script of this repository that a `run:` step names exists;
#   - no `run:` step expands an expression: a value reaches the shell through
#     `env:`, where it is data;
#   - every action is pinned to a commit;
#   - the permissions of a workflow are written down, and read-only at the top;
#     only the release job may write;
#   - the steps of the composite actions in .github/actions/ hold to the same;
#   - ci.yml has the job `CI gate`, always run, that needs every other job.
#
# Usage: bash scripts/check-workflows.sh [repo-root]
# Needs: bash, ruby (its YAML parser; macOS and the runners ship it).
# Exit: 0 all hold, 1 one does not, 2 it cannot run.
set -euo pipefail

cd "${1:-$(dirname "$0")/..}"
command -v ruby >/dev/null 2>&1 || {
	echo "check-workflows: ruby not found" >&2
	exit 2
}
exec ruby -ryaml - <<'RUBY'
problems = []
steps = 0
files = Dir.glob(".github/workflows/*.{yml,yaml}").sort
problems << "there is no workflow" if files.empty?
script = %r{(?<![\w./-])(?:\./)?((?:[\w.-]+/)*[\w.-]+\.(?:sh|lua|py))(?![\w/])}

# The one job that may do more than read.
WIDER = { ["auto-release.yml", "release"] => { "contents" => "write" } }.freeze

check_steps = lambda do |where, list|
  list.each_with_index do |step, index|
    steps += 1
    name = "#{where}: #{step["name"] || "step #{index + 1}"}"
    problems << "#{name}: neither `run` nor `uses`" unless step["run"] || step["uses"]
    if step["uses"].to_s.start_with?("./")
      action = File.join(step["uses"], "action.yml")
      problems << "#{name}: #{action} does not exist" unless File.file?(action)
    elsif step["uses"] && step["uses"] !~ /@[0-9a-f]{40}\z/
      problems << "#{name}: #{step["uses"]} is not pinned to a commit"
    end
    run = step["run"] or next
    problems << "#{name}: an expression inside `run`; pass it through `env`" if run.include?("${{")
    base = step["working-directory"] || "."
    run.scan(script).flatten.uniq.each do |path|
      problems << "#{name}: #{path} does not exist" unless File.file?(File.join(base, path))
    end
  end
end

Dir.glob(".github/actions/**/action.{yml,yaml}").sort.each do |file|
  action = YAML.load(File.read(file)) rescue nil
  list = action.is_a?(Hash) && action["runs"].is_a?(Hash) ? action["runs"]["steps"] : nil
  if list.is_a?(Array) && !list.empty?
    check_steps.call(file, list)
  else
    problems << "#{file}: not a composite action with steps"
  end
end

files.each do |file|
  begin
    flow = YAML.load(File.read(file))
  rescue StandardError, Psych::SyntaxError => e
    problems << "#{file}: not valid YAML: #{e.message}"
    next
  end
  jobs = flow.is_a?(Hash) ? flow["jobs"] : nil
  unless jobs.is_a?(Hash) && !jobs.empty?
    problems << "#{file}: no jobs"
    next
  end
  unless flow["permissions"] == { "contents" => "read" }
    problems << "#{file}: the permissions at the top are not `contents: read`"
  end
  jobs.each do |id, job|
    where = "#{file}: #{id}"
    unless job["steps"].is_a?(Array) && !job["steps"].empty?
      problems << "#{where}: no steps"
      next
    end
    problems << "#{where}: no runs-on" unless job["runs-on"]
    wider = job["permissions"]
    unless wider.nil? || WIDER[[File.basename(file), id]] == wider
      problems << "#{where}: permissions that this check does not know: #{wider.inspect}"
    end
    check_steps.call(where, job["steps"])
  end
  next unless File.basename(file) == "ci.yml"
  gate, others = jobs.partition { |_, job| job["name"] == "CI gate" }
  if gate.length != 1
    problems << "#{file}: not exactly one job named `CI gate`"
  else
    missing = others.map(&:first) - Array(gate[0][1]["needs"])
    problems << "#{file}: `CI gate` does not need #{missing.join(", ")}" unless missing.empty?
    problems << "#{file}: `CI gate` is not always run" unless gate[0][1]["if"].to_s.include?("always()")
  end
end

if problems.empty?
  puts "check-workflows: OK (#{files.length} workflows, #{steps} steps)"
else
  problems.each { |line| warn "check-workflows: #{line}" }
  warn "check-workflows: FAIL (#{problems.length})"
  exit 1
end
RUBY
