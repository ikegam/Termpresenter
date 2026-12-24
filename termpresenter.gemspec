# frozen_string_literal: true

require_relative "lib/termpresenter/version"

Gem::Specification.new do |spec|
  spec.name = "termpresenter"
  spec.version = Termpresenter::VERSION
  spec.summary = "Presentations inside a terminal"
  spec.description = "Shows Markdown slides in a terminal, in letters large enough for the back row. Plain Ruby, no dependencies."
  spec.authors = ["Hiroyuki Ikegami"]
  spec.email = ["ikegam@mixallow.net"]
  spec.homepage = "https://github.com/ikegam/Termpresenter"
  spec.license = "MIT"
  spec.metadata = { "source_code_uri" => spec.homepage, "rubygems_mfa_required" => "true" }
  spec.files = Dir["lib/**/*.rb", "bin/*", "images/*", "presen.md", "README.md", "LICENSE.txt"]
  spec.bindir = "bin"
  spec.executables = ["tmptr"]
  spec.required_ruby_version = ">= 3.2"
end
