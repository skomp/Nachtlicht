# Static checks for .github/workflows/*.yml. Psych parses the bare key `on:`
# as the boolean true, hence doc[true] || doc["on"].
require "yaml"

SECRETS = %w[
  DEVELOPER_ID_CERT_P12 DEVELOPER_ID_CERT_PASSWORD DEVELOPER_ID_IDENTITY
  DEVELOPER_ID_INSTALLER_IDENTITY NOTARY_KEY_P8 NOTARY_KEY_ID NOTARY_ISSUER_ID
].freeze
DEFAULT_RUNNER = '["self-hosted","macOS","ARM64"]'.freeze

@errors = []
def check(ok, msg)
  @errors << msg unless ok
end

files = Dir.glob(".github/workflows/*").select { |f| File.file?(f) }.sort
check(files.map { |f| File.basename(f) } == %w[ci.yml release.yml],
      "expected exactly ci.yml and release.yml, got #{files.inspect}")

files.each do |f|
  name = File.basename(f)
  doc = YAML.safe_load(File.read(f), aliases: false) || {}
  on = doc[true] || doc["on"] || {}
  on = {} unless on.is_a?(Hash)
  check(on.keys == ["workflow_dispatch"], "#{name}: triggers must be exactly workflow_dispatch, got #{on.keys.inspect}")
  runner = on.dig("workflow_dispatch", "inputs", "runner") || {}
  check(runner["default"] == DEFAULT_RUNNER, "#{name}: runner default must be #{DEFAULT_RUNNER}, got #{runner['default'].inspect}")
  check(runner["type"] == "string", "#{name}: runner input must be a string")

  jobs = doc["jobs"] || {}
  check(!jobs.empty?, "#{name}: no jobs")
  jobs.each do |jn, job|
    check(job["timeout-minutes"].is_a?(Integer), "#{name}/#{jn}: timeout-minutes missing")
    check(job["runs-on"] == "${{ fromJSON(inputs.runner) }}", "#{name}/#{jn}: runs-on must be fromJSON(inputs.runner)")
    (job["steps"] || []).each do |s|
      next unless s["uses"]
      check(s["uses"] =~ /\A[\w.-]+\/[\w.-]+@[0-9a-f]{40}\z/, "#{name}/#{jn}: action not pinned to a 40-hex SHA: #{s['uses']}")
    end
    (job["steps"] || []).each do |s|
      run = s["run"].to_s
      check(run !~ /echo[^\n]*\$\{\{\s*secrets\./, "#{name}/#{jn}: step echoes a secret: #{s['name']}")
    end
  end
  check(doc["concurrency"].is_a?(Hash) && doc["concurrency"]["cancel-in-progress"] == false,
        "#{name}: concurrency with cancel-in-progress false required")

  case name
  when "ci.yml"
    check(doc["permissions"] == { "contents" => "read" }, "ci.yml: permissions must be {contents: read}")
  when "release.yml"
    check(doc["permissions"] == { "contents" => "write" }, "release.yml: permissions must be {contents: write}")
    steps = doc.dig("jobs", "release", "steps") || []
    check(!steps.empty?, "release.yml: job 'release' with steps required")
    first = steps.first || {}
    SECRETS.each do |s|
      check(first["run"].to_s.include?(s), "release.yml: first step does not mention #{s}")
      check(first.dig("env", s).to_s == "${{ secrets.#{s} }}", "release.yml: first step env lacks #{s}")
    end
    check(first["uses"].nil?, "release.yml: first step must not be an action (secrets check before checkout)")
    ichk = steps.index { |s| s["name"].to_s.include?("Check tag") }
    ibuild = steps.index { |s| s["run"].to_s.include?("build-app.sh") }
    icheckout = steps.index { |s| s["uses"].to_s.start_with?("actions/checkout@") }
    check(ichk && ibuild && ichk < ibuild, "release.yml: 'Check tag' must come before build-app.sh")
    check(icheckout && ichk && icheckout < ichk, "release.yml: checkout must come before 'Check tag'")
    check(icheckout && icheckout > 0, "release.yml: checkout must come after the secrets check")
    cleanup = steps.last || {}
    check(cleanup["if"].to_s.strip == "always()", "release.yml: last step must have if: always()")
    check(cleanup["run"].to_s.include?("security delete-keychain"), "release.yml: cleanup must run security delete-keychain")
    p8 = steps.find { |s| s["run"].to_s.include?("notary.p8") && s["run"].to_s.include?("NOTARY_KEY_P8") }
    check(p8 && p8["run"].to_s =~ /base64 --decode > "\$RUNNER_TEMP\/notary\.p8"/, "release.yml: NOTARY_KEY_P8 must be base64-decoded into notary.p8")
    check(steps.count { |s| s["run"].to_s.include?("gh release create") } == 1, "release.yml: exactly one gh release create")
    draft = steps.find { |s| s["run"].to_s.include?("gh release create") } || {}
    %w[Nachtlicht-$VERSION.pkg Nachtlicht-Extended-$VERSION.pkg].each do |f|
      check(draft["run"].to_s.include?("$RUNNER_TEMP/dist/#{f}\""), "release.yml: draft release must attach #{f}")
      check(draft["run"].to_s.include?("$RUNNER_TEMP/dist/#{f}.sha256\""), "release.yml: draft release must attach #{f}.sha256")
    end
    check(draft["run"].to_s !~ /\.app|\.zip/, "release.yml: attach installer packages only, no .app or .zip")
  end
end

if @errors.empty?
  puts "workflow checks OK (#{files.size} files)"
else
  @errors.each { |e| warn "FAIL: #{e}" }
  exit 1
end
