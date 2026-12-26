require 'open3'
require 'tempfile'

# Test Utilities

@tests = 0
@test_description = 0

# Setup

@systmp = Dir.mktmpdir
at_exit { FileUtils.remove_dir @systmp }

def try(descr)
  start = Time.now
  @tests += 1
  @test_description = descr
  yield
  delta = format('%.3f', Time.now - start)
  delta = "\e[37m#{delta}\e[39m"
  puts "#{delta}: #{descr}"
end

def eq(result, expected)
  a = result.to_s.gsub(/^/, '> ')
  b = expected.to_s.gsub(/^/, '< ')
  raise "\"#{@test_description}\"\n#{a}\n#{b}" unless result == expected
end

puts "\e[32m---\e[39m"

# Functional tests - line mode

try 'Replace a line, optionally append' do
  fn = "test_#{@tests}.txt"
  dst = "#{@systmp}/#{fn}"
  File.write(dst, "a=2\nb=3\n")
  cmd = "#{Dir.pwd}/../rsub -A -r 'a=[0-9]' -l 'a=5' #{dst}"
  out, err, status = Open3.capture3(cmd, chdir: @systmp)
  eq err, ''
  eq out.gsub(/[-+]{3}(.*)\n/, ''),
     "@@ -1,2 +1,2 @@\n" \
     "-a=2\n" \
     "+a=5\n " \
     "b=3\n"
  eq status.success?, true
end

try 'Handle input containing special characters' do
  fn = "test ~!@()_+ #{@tests}.txt"
  dst = "#{@systmp}/#{fn}"
  File.write(dst, "a = 2\nb = 3\n")
  cmd = "#{Dir.pwd}/../rsub -r 'a = [0-9]' -l 'a &= 5' '#{dst}'"
  out, err, status = Open3.capture3(cmd, chdir: @systmp)
  eq err, ''
  eq out.gsub(/[-+]{3}(.*)\n/, ''),
     "@@ -1,2 +1,2 @@\n" \
     "-a = 2\n" \
     "+a &= 5\n " \
     "b = 3\n"
  eq status.success?, true
end

try 'Append a line' do
  fn = "test_#{@tests}.txt"
  dst = "#{@systmp}/#{fn}"
  File.write(dst, "a=2\nb=3\n")
  cmd = "#{Dir.pwd}/../rsub -A -r 'c=[0-9]' -l 'c=5' #{dst}"
  out, err, status = Open3.capture3(cmd, chdir: @systmp)
  eq err, ''
  eq out.gsub(/[-+]{3}(.*)\n/, ''),
     "@@ -1,2 +1,3 @@\n " \
     "a=2\n " \
     "b=3\n" \
     "+c=5\n"
  eq status.success?, true
end

try 'No change' do
  fn = "test_#{@tests}.txt"
  dst = "#{@systmp}/#{fn}"
  File.write(dst, "a=2\nb=3\n")
  cmd = "#{Dir.pwd}/../rsub -r 'a=[0-9]' -l 'a=2' #{dst}"
  out, err, status = Open3.capture3(cmd, chdir: @systmp)
  eq err, ''
  eq out, ''
  eq status.exitstatus, 1
end

try 'Unable to open file' do
  dst = '/bogus/test.txt'
  cmd = "#{Dir.pwd}/../rsub -A -r xx -l yy #{dst}"
  out, err, status = Open3.capture3(cmd, chdir: @systmp)
  eq err, "rsub: file not found: /bogus/test.txt\n"
  eq out, ''
  eq status.exitstatus, 3
end

# Functional tests - block mode

try 'Add a new a block' do
  fn = "test_#{@tests}.txt"
  dst = "#{@systmp}/#{fn}"
  File.write(dst, "listen_address = '*'\n")
  cmd = <<~CMD
    #{Dir.pwd}/../rsub #{dst} <<EOF
    log_min_duration_statement = 20
    log_hostname = on
    EOF
  CMD
  out, err, status = Open3.capture3(cmd, chdir: @systmp)
  eq err, ''
  eq out.gsub(/[-+]{3}(.*)\n/, ''), <<~RESULT
    @@ -1 +1,5 @@
     listen_address = '*'
    +# start managed block
    +log_min_duration_statement = 20
    +log_hostname = on
    +# end managed block
  RESULT
  eq status.success?, true
end

try 'Update a block' do
  fn = "test_#{@tests}.txt"
  dst = "#{@systmp}/#{fn}"
  File.write(dst, <<~CONTENTS)
    listen_address = '*'
    # start managed block
    log_hostname = on
    # end managed block
  CONTENTS
  cmd = <<~CMD
    #{Dir.pwd}/../rsub #{dst} <<EOF
    log_min_duration_statement = 20
    log_hostname = on
    EOF
  CMD
  out, err, status = Open3.capture3(cmd, chdir: @systmp)
  eq err, ''
  eq out.gsub(/[-+]{3}(.*)\n/, ''), <<~RESULT
    @@ -1,4 +1,5 @@
     listen_address = '*'
     # start managed block
    +log_min_duration_statement = 20
     log_hostname = on
     # end managed block
  RESULT
  eq status.success?, true
  eq Dir["#{@systmp}/rsub_*"], []
end

try 'Ensure that a relative target cannot be used' do
  fn = "test_#{@tests}.txt"
  dst = "#{@systmp}/#{fn}"
  File.write(dst, "a=2\nb=3\n")
  cmd = "#{Dir.pwd}/../rsub -A -r 'a=[0-9]' -l 'a=5' #{fn}"
  out, err, status = Open3.capture3(cmd, chdir: @systmp)
  eq err, "rsub: #{fn} is not an absolute path\n"
  eq out, ''
  eq status.exitstatus, 1
  eq Dir["#{@systmp}/rsub_*"], []
end

# Structured regular expressions

try 'Narrow selection, delete content' do
  dst = "#{@systmp}/test_#{@tests}.txt"
  File.write dst, <<~CONF
    *.err;kern.warning;auth.notice;mail.crit  /dev/console
    *.notice;authpriv.none;kern.debug;lpr.info;mail.crit;news.err   /var/log/messages
  CONF
  cmd = "#{Dir.pwd}/../rsub -x '.+/dev/console' -x '..err;' -d #{dst}"
  out, err, status = Open3.capture3(cmd, chdir: @systmp)
  eq err, ''
  eq out.gsub(/[-+]{3}(.*)\n/, ''), <<~RESULT
    @@ -1,2 +1,2 @@
    -*.err;kern.warning;auth.notice;mail.crit  /dev/console
    +kern.warning;auth.notice;mail.crit  /dev/console
     *.notice;authpriv.none;kern.debug;lpr.info;mail.crit;news.err   /var/log/messages
  RESULT
  eq status.exitstatus, 0
end

try 'Select line, insert content' do
  dst = "#{@systmp}/test_#{@tests}.txt"
  File.write dst, <<~CONF
    #slaac hwaddr
    slaac private
  CONF
  cmd = "#{Dir.pwd}/../rsub -x '^slaac private' -i '#' #{dst}"
  out, err, status = Open3.capture3(cmd, chdir: @systmp)
  eq err, ''
  eq out.gsub(/[-+]{3}(.*)\n/, ''), <<~RESULT
    @@ -1,2 +1,2 @@
     #slaac hwaddr
    -slaac private
    +#slaac private
  RESULT
  eq status.exitstatus, 0
end

try 'Select text using special characters' do
  dst = "#{@systmp}/test_#{@tests}.txt"
  File.write dst, <<~CONF
    SELECT 1 /* a comment */
  CONF
  cmd = "#{Dir.pwd}/../rsub -x '/\\*.+\\*/' -i '_' #{dst}"
  out, err, status = Open3.capture3(cmd, chdir: @systmp)
  eq err, ''
  eq out.gsub(/[-+]{3}(.*)\n/, ''), <<~RESULT
    @@ -1 +1 @@
    -SELECT 1 /* a comment */
    +SELECT 1 _/* a comment */
  RESULT
  eq status.exitstatus, 0
end
try 'Ignore empty search pattern' do
  dst = "#{@systmp}/test_#{@tests}.txt"
  File.write dst, <<~CONF
    domain lan
  CONF
  cmd = "#{Dir.pwd}/../rsub -x '' -i '_' -a '__' #{dst}"
  out, err, status = Open3.capture3(cmd, chdir: @systmp)
  eq err, ''
  eq out, ''
  eq status.exitstatus, 1
end

try 'Append text after section heading' do
  dst = "#{@systmp}/test_#{@tests}.txt"
  File.write dst, <<~CONF
    [global]
    a = one
    [auth]
    b = two
    c = three
    [log]
    d = four
  CONF
  cmd = "#{Dir.pwd}/../rsub -y 'auth' -y '\\[.+\\]' -x 'e = ' -a 'e = five' #{dst}"
  out, err, status = Open3.capture3(cmd, chdir: @systmp)
  eq err, ''
  eq out.gsub(/[-+]{3}(.*)\n/, ''), <<~RESULT
    @@ -4,4 +4,5 @@
     b = two
     c = three
    +e = five
     [log]
     d = four
  RESULT
  eq status.exitstatus, 0
end

try 'Replace within section heading' do
  dst = "#{@systmp}/test_#{@tests}.txt"
  File.write dst, <<~CONF
    [global]
    a = one
    [auth]
    b = two
    c = three
    [log]
    d = four
  CONF
  cmd = "#{Dir.pwd}/../rsub -y 'auth' -y '\\[.+\\]' -x '[ac] = .+' -c 'c = five' #{dst}"
  out, err, status = Open3.capture3(cmd, chdir: @systmp)
  eq err, ''
  eq out.gsub(/[-+]{3}(.*)\n/, ''), <<~RESULT
    @@ -3,5 +3,5 @@
     [auth]
     b = two
    -c = three
    +c = five
     [log]
     d = four
  RESULT
  eq status.exitstatus, 0
end
