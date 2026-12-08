# Rearrange the Omarchy bar like the Windows taskbar: Start and app buttons
# on the left; at the right, the overflow arrow, Quick Settings and the clock.
# Every other status widget moves into the overflow pop-up, keeping its
# settings. Running it again changes nothing.
def entries: [.bar.layout // {} | (.left, .centerBegin, .center, .centerEnd, .right, .tray) // [] | .[]];
def placed: ["omarchy.menu", "omarchy.workspaces", "omarchy.tray", "omarchy.clock", "omarchy.indicators",
             "familiar.menu", "familiar.taskbar", "familiar.tray", "familiar.quick"];
def find($all; $id): ($all | map(select(.id == $id)) | first) // {id: $id};

entries as $all
| (find($all; "familiar.tray")
   | if keys == ["id"] then . + (find($all; "omarchy.tray") | del(.id)) else . end) as $tray
| (find($all; "familiar.taskbar")
   | if has("pinned") then . else . + {pinned: ($ARGS.named.pinned // [])} end) as $taskbar
| (find($all; "omarchy.clock") + {format: "h:mm AP\nM/d/yyyy", formatAlt: "dddd, d MMMM yyyy"}) as $clock
| .bar.position = "bottom"
| .bar.background = "opaque"
| .dock.visibility = "off"
| .bar.layout = {
    left: [find($all; "familiar.menu"), $taskbar],
    centerBegin: [], center: [], centerEnd: [],
    right: [find($all; "omarchy.indicators"), $tray, find($all; "familiar.quick"), $clock],
    tray: (reduce ($all[] | select(.id as $i | placed | index($i) | not)) as $e
             ([]; if map(.id) | index($e.id) then . else . + [$e] end))
  }
