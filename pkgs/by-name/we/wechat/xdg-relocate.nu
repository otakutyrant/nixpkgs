#!@nu@ --no-config-file

def xdg-path [value: any, fallback: string]: nothing -> string {
    if ($value | default "" | str starts-with "/") {
        $value
    } else {
        $env.HOME | path join $fallback
    }
}

def --wrapped main [program: string, ...args: string]: nothing -> nothing {
    let data = xdg-path $env.XDG_DATA_HOME? .local/share
    let config = xdg-path $env.XDG_CONFIG_HOME? .config
    let root = $data | path join wechat
    let private = $root | path join xdg-home
    if $env.HOME == $private {
        exec $program ...$args
    }

    let documents = with-env {XDG_CONFIG_HOME: $config} { ^"@userDir@" DOCUMENTS }
    for path in [
        ($env.HOME | path join .xwechat)
        ($env.HOME | path join xwechat_files)
        ($env.HOME | path join Documents xwechat_files)
        ($documents | path join xwechat_files)
    ] {
        if ($path | path exists --no-symlink) {
            let message = $"Existing WeChat data at ($path). Disable enableXdg or back up and migrate your data to ($root) before starting WeChat."
            print --stderr $message
            ^"@notify@" --app-name=WeChat "WeChat cannot start" $message | complete | ignore
            exit 1
        }
    }

    let profile = $root | path join profile
    let files = $root | path join files
    let messages = $root | path join messages
    let settings = $private | path join .config
    let docs = $private | path join Documents
    ^"@install@" -d -m 0700 -- $root $private $profile $files $messages $settings $docs

    let source = $config | path join user-dirs.dirs
    let entries = if ($source | path exists) {
        open --raw $source
        | lines
        | where {|line| $line =~ '^XDG_[A-Z0-9_]+_DIR=' and $line !~ '^XDG_DOCUMENTS_DIR=' }
        | each {|line| $line | str replace --all '$HOME' $env.HOME }
    } else { [] }
    let tmp = ^"@mktemp@" -- ($settings | path join user-dirs.XXXXXXXX)
    $entries | append 'XDG_DOCUMENTS_DIR="$HOME/Documents"' | to text | save --force $tmp
    ^"@mv@" -T -- $tmp ($settings | path join user-dirs.dirs)

    let mounts = [
        --dev-bind / /
        --bind $profile ($private | path join .xwechat)
        --bind $files ($private | path join xwechat_files)
        --bind $messages ($docs | path join xwechat_files)
        --setenv HOME $private
        --setenv XDG_CONFIG_HOME $settings
        --setenv XDG_DOCUMENTS_DIR $docs
        --setenv XDG_DATA_HOME $data
        --setenv XDG_CACHE_HOME (xdg-path $env.XDG_CACHE_HOME? .cache)
        --setenv XDG_STATE_HOME (xdg-path $env.XDG_STATE_HOME? .local/state)
    ]
    exec "@bwrap@" ...$mounts -- $program ...$args
}
