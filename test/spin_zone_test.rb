require "spin_zone"

puts "version=#{SpinZone::VERSION}"
puts "init_count=#{SpinZone.init_count}"
puts "ascii=#{SpinZone.label("ruby")}"
puts "trimmed=#{SpinZone.label("  spinel  ")}"
puts "unicode=#{SpinZone.label("ルビー ruby")}"
puts "tags=#{SpinZone.join_tags(["ruby", "", "  ", "ルビー", nil, "native"])}"
puts "empty_tags=#{SpinZone.join_tags([])}"

begin
  SpinZone.label("   ")
  puts "blank_error=missed"
rescue ArgumentError => e
  puts "blank_error=#{e.message}"
end

begin
  SpinZone.label(nil)
  puts "nil_error=missed"
rescue ArgumentError => e
  puts "nil_error=#{e.message}"
end
