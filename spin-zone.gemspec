require_relative "lib/spin_zone/version"

Gem::Specification.new do |spec|
  spec.name = "spin-zone"
  spec.version = SpinZone::VERSION
  spec.authors = ["Ruby Spins Maintainers"]
  spec.summary = "Time zones for CRuby and Spinel using system TZif zoneinfo and POSIX TZ rules."
  spec.description = "Dependency-free IANA time zone library reading TZif v2/v3 zoneinfo files and POSIX TZ " \
                     "footer rules for UTC/local conversion, DST transitions, and local day bounds on CRuby and Spinel."
  spec.homepage = "https://github.com/rubyspins/spin-zone"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.4"

  spec.files = [
    "CHANGELOG.md",
    "LICENSE",
    "README.md",
    "spin.toml",
    "spin-zone.rb",
    "spin_zone.rb",
    *Dir.glob("lib/**/*.rb", base: __dir__).sort,
    *Dir.glob("sig/**/*.rbs", base: __dir__).sort
  ].uniq
  spec.require_paths = ["lib"]
  spec.add_development_dependency "rbs", ">= 3.4", "< 5"
  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/rubyspins/spin-zone"
  spec.metadata["changelog_uri"] = "https://github.com/rubyspins/spin-zone/blob/main/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"
end
