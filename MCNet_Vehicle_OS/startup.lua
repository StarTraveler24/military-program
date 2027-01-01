-- Starts the MCNet program chosen at install time.
local f = fs.open("/mcnet/role", "r")
local role = f and f.readAll():match("%S+") or "vehicle"
if f then f.close() end
local program = ({ vehicle = "vehicle_os", command = "vehicle_command", scout = "scout", gps = "gps_host" })[role] or "vehicle_os"
shell.setPath(shell.path() .. ":/mcnet")
shell.run("/mcnet/" .. program .. ".lua")
