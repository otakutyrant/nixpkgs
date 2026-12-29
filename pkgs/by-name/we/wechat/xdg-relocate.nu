#!@nu@ --no-config-file

def xdg-path [value: any, fallback: string]: nothing -> string {
    if ($value | default "" | str starts-with "/") {
        $value
    } else {
        $env.HOME | path join $fallback
    }
}

def fail [message: string] {
    print --stderr $message
    ^"@notify@" --app-name=WeChat "WeChat cannot start" $message | complete | ignore
    exit 1
}

def identity [path: string] {
    ^"@stat@" --format=%d:%i -- $path
}

def --wrapped main [program: string, ...args: string]: nothing -> nothing {
    let home = $env.HOME
    let nested = ($home | path split | last 2) == [wechat xdg-home]
    let data = if $nested {
        let base = $home | path dirname --num-levels 2
        if ($env.XDG_DATA_HOME? | default "" | str starts-with "/") and ($env.XDG_DATA_HOME | path split) != ($base | path split) {
            fail "Private WeChat HOME does not match XDG_DATA_HOME."
        }
        $base
    } else {
        xdg-path $env.XDG_DATA_HOME? .local/share
    }
    let root = $data | path join wechat
    let private = $root | path join xdg-home
    let settings = $private | path join .config
    let docs = $private | path join Documents
    let profile = $root | path join profile
    let files = $root | path join files
    let messages = $root | path join messages
    let binds = [
        [source, destination];
        [$profile, ($private | path join .xwechat)]
        [$files, ($private | path join xwechat_files)]
        [$messages, ($docs | path join xwechat_files)]
    ]
    let directories = [$root $private $settings $docs] | append $binds.source | append $binds.destination
    let allowed = if $nested { [dir] } else { [dir null] }
    for path in $directories {
        if ($path | path type) not-in $allowed {
            fail $"Expected a directory at ($path)."
        }
    }

    if $nested {
        for bind in $binds {
            if (identity $bind.source) != (identity $bind.destination) {
                fail $"Invalid WeChat bind at ($bind.destination)."
            }
        }
        $env.XDG_DATA_HOME = $data
        $env.XDG_CONFIG_HOME = $settings
        $env.XDG_DOCUMENTS_DIR = $docs
        exec $program ...$args
    }

    let config = xdg-path $env.XDG_CONFIG_HOME? .config
    let documents = with-env {XDG_CONFIG_HOME: $config} { ^"@userDir@" DOCUMENTS }
    let migrations = [
        [source, target];
        [($home | path join .xwechat), $profile]
        [($home | path join xwechat_files), $files]
        [($home | path join Documents xwechat_files), $messages]
        [($documents | path join xwechat_files), $messages]
    ] | uniq | where {|entry| $entry.source | path exists --no-symlink }
    if not ($migrations | is-empty) {
        let mappings = $migrations | each {|entry|
            let conflict = if ($entry.target | path exists --no-symlink) { " (target exists)" } else { "" }
            let shared = if ($migrations | where target == $entry.target | length) > 1 {
                " (multiple sources, merge manually)"
            } else { "" }
            $"($entry.source) -> ($entry.target)($conflict)($shared)"
        } | str join (char newline)
        fail $"Disable enableXdg or back up and migrate WeChat data manually. Do not overwrite existing data.(char newline)($mappings)"
    }

    for path in $binds.destination {
        if ($path | path exists) and not (ls --all $path | is-empty) {
            fail $"Refusing to hide existing data at ($path)."
        }
    }
    let userDirs = $settings | path join user-dirs.dirs
    if ($userDirs | path type) not-in [null file] {
        fail $"Expected a regular file at ($userDirs)."
    }
    ^"@mkdir@" -p -m 0700 -- ...$directories

    let source = $config | path join user-dirs.dirs
    let entries = if ($source | path exists) {
        open --raw $source
        | lines
        | where {|line| $line =~ '^XDG_[A-Z0-9_]+_DIR=' and $line !~ '^XDG_DOCUMENTS_DIR=' }
        | each {|line| $line | str replace --all '$HOME' $env.HOME }
    } else { [] }
    let tmp = ^"@mktemp@" -- ($settings | path join user-dirs.XXXXXXXX)
    $entries | append 'XDG_DOCUMENTS_DIR="$HOME/Documents"' | to text | save --force $tmp
    ^"@mv@" -fT -- $tmp $userDirs

    let mounts = $binds | each {|bind| [--bind $bind.source $bind.destination] } | flatten
    let environment = [
        --setenv HOME $private
        --setenv XDG_CONFIG_HOME $settings
        --setenv XDG_DOCUMENTS_DIR $docs
        --setenv XDG_DATA_HOME $data
        --setenv XDG_CACHE_HOME (xdg-path $env.XDG_CACHE_HOME? .cache)
        --setenv XDG_STATE_HOME (xdg-path $env.XDG_STATE_HOME? .local/state)
    ]
    exec "@bwrap@" --dev-bind / / ...$mounts ...$environment -- $program ...$args
}
