# ~*~ encoding: utf-8 ~*~
path = File.join(File.dirname(__FILE__), "helper")
require File.expand_path(path)
require 'tmpdir'

context "File" do
  setup do
    @wiki = Gollum::Wiki.new(testpath("examples/lotr.git"))
  end

  test 'canonical_path method does not allow path traversal exploit' do
    page_file_dir = nil
    dir = 'pages'
    file = '../../'
    assert_equal Gollum::File.canonical_path(dir, file, page_file_dir: page_file_dir), ''
    page_file_dir = 'pages'
    assert_equal Gollum::File.canonical_path(dir, file, page_file_dir: page_file_dir), 'pages'
    # also removes leading slashes
    assert_equal Gollum::File.canonical_path('/foo/bar', page_file_dir: page_file_dir), 'pages/foo/bar'
  end

  test "existing file" do
    commit = @wiki.repo.commits.first
    file   = @wiki.file("Mordor/todo.txt")
    assert_equal "[ ] Write section on Ents\n", file.raw_data
    assert_equal 'todo.txt', file.name
    assert_equal commit.id, file.version.id
    assert_equal commit.author.name, file.version.author.name
  end

  test "accessing tree" do
    assert_nil @wiki.file("Mordor")
  end
end

context "File with checkout" do
  setup do
    @path = cloned_testpath("examples/lotr.git")
    @wiki = Gollum::Wiki.new(@path)
  end

  teardown do
    FileUtils.rm_rf(@path)
  end

  test "symbolic link" do
    file = @wiki.file("Data-Two.csv")

    assert_match(/^FirstName,LastName\n/, file.raw_data)
  end

  test "on disk file detection" do
    file = @wiki.file("Bilbo-Baggins.md", 'master', true)
    assert file.on_disk?
  end

  test "on disk file access" do
    file = @wiki.file("Bilbo-Baggins.md", 'master', true)
    path = file.on_disk_path

    assert ::File.exist?(path)
    assert_match(/^# Bilbo Baggins[\n\r]+Bilbo Baggins/, IO.read(path))
  end

  test "symbolic link, with on-disk" do
    file = @wiki.file("Data-Two.csv", 'master', true)

    if ::Gollum::File::FS_SUPPORT_SYMLINKS
      assert file.on_disk?
      assert_match(/Data\.csv$/, file.on_disk_path)
      assert_match(/^FirstName,LastName\n/, IO.read(file.on_disk_path))
    else
      assert !file.on_disk?
    end
    assert_match(/^FirstName,LastName\n/, file.raw_data)
  end

  test "create new file" do
    file = @wiki.file('bla/NewFile.myblob')
    assert_nil file
    @wiki.write_file('/bla/NewFile.myblob', 'MY NEW FILE', {})
    file = @wiki.file('bla/NewFile.myblob')
    assert_equal file.raw_data, 'MY NEW FILE'
  end
end

# Regression tests for the symlink path-traversal / arbitrary-file-read issue:
# a committed symlink whose target escapes the repo working tree must NOT be
# followed when reading file contents or resolving an on-disk reference.
# In-repo symlinks (e.g. lotr.git's Data-Two.csv -> Data.csv) must keep working;
# that is covered by the "symbolic link" tests in the "File with checkout" context.
context "File symlink containment" do
  setup do
    @outside_dir  = Dir.mktmpdir('outside')
    @secret_path  = File.join(@outside_dir, 'SECRET.txt')
    File.write(@secret_path, "TOP-SECRET-arbitrary-file-read")

    @repo = Dir.mktmpdir('wiki')
    Dir.chdir(@repo) do
      system('git init -q') or raise 'git init failed'
      system('git config user.email t@t.t && git config user.name t')
      File.write('Home.md', '# Home')
      # Relative symlink that climbs out of the repo to the outside sentinel.
      depth  = @repo.split('/').size + 2
      target = ('../' * depth) + @secret_path.sub(%r{^/}, '')
      File.symlink(target, 'leak.md')
      system('git add -A && git commit -qm init') or raise 'git commit failed'
    end
    @wiki = Gollum::Wiki.new(@repo)
  end

  teardown do
    FileUtils.rm_rf(@repo)
    FileUtils.rm_rf(@outside_dir)
  end

  test "raw_data does not follow a symlink that escapes the repo" do
    file = @wiki.file('leak.md', @wiki.ref, false)
    assert_not_nil file
    assert !file.raw_data.to_s.include?('TOP-SECRET'),
      'symlink escaping the repo leaked an outside file via raw_data'
  end

  test "on-disk reference does not escape the repo via a symlink" do
    file = @wiki.file('leak.md', @wiki.ref, true)
    assert_not_nil file
    if file.on_disk?
      real_root = ::File.realpath(::File.join(@wiki.repo.path, '..'))
      real_path = (::File.realpath(file.on_disk_path) rescue nil)
      assert(real_path && real_path.start_with?(real_root + ::File::SEPARATOR),
        "on_disk_path escaped the repo root: #{file.on_disk_path.inspect}")
    end
    assert !file.raw_data.to_s.include?('TOP-SECRET'),
      'symlink escaping the repo leaked an outside file via on-disk read'
  end
end
