extends JHPlugin
var service=preload("service.gd").new()
func on_enable()->void:
    service.start()
func on_disable()->void:
    service.stop()
