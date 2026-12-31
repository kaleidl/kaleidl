# frozen_string_literal: true

# Statement coverage of the rspec suite via Ruby's stdlib Coverage
# (kaleidl/kaleidl#123). No new gems: only the standard library plus
# the rspec development dependency.
#
#   bundle exec ruby tools/coverage.rb [rspec args...]
#
# Runs the suite under Coverage, prints the statement-coverage summary
# for lib/ and, when GITHUB_STEP_SUMMARY is set, appends it to the job
# summary. Exits with rspec's status.

require "coverage"
require "rspec/core"

ROOT = File.expand_path("..", __dir__)
LIB_DIR = File.join(ROOT, "lib")
LIB_PREFIX = "#{LIB_DIR}#{File::SEPARATOR}".freeze

Coverage.start(lines: true)
status = RSpec::Core::Runner.run(["spec", *ARGV])
result = Coverage.result

rows = result.filter_map do |path, data|
  full_path = File.expand_path(path)
  next unless full_path.start_with?(LIB_PREFIX) && full_path.end_with?(".rb")

  lines = data.fetch(:lines).compact
  next if lines.empty?

  covered = lines.count(&:positive?)
  [full_path.delete_prefix("#{ROOT}#{File::SEPARATOR}"), covered, lines.length]
end.sort_by(&:first)

total_covered = rows.sum { |_path, covered, _total| covered }
total_lines = rows.sum { |_path, _covered, total| total }

def percent(covered, total)
  return 100.0 if total.zero?

  (covered * 100.0 / total).round(1)
end

summary = []
summary << "## Statement coverage (rspec)"
summary << ""
summary << "| File | Covered | Total | % |"
summary << "| --- | ---: | ---: | ---: |"
rows.each do |path, covered, total|
  summary << format(
    "| `%<path>s` | %<covered>d | %<total>d | %<pct>.1f%% |",
    path: path, covered: covered, total: total, pct: percent(covered, total),
  )
end
summary << format(
  "| **Total** | **%<covered>d** | **%<total>d** | **%<pct>.1f%%** |",
  covered: total_covered, total: total_lines, pct: percent(total_covered, total_lines),
)
summary << ""
summary << "Statement coverage of files under `lib/` loaded by the suite."

text = "#{summary.join("\n")}\n"
puts text
summary_path = ENV.fetch("GITHUB_STEP_SUMMARY", nil)
File.open(summary_path, "a") { |file| file.write(text) } if summary_path && !summary_path.empty?

exit(status)
