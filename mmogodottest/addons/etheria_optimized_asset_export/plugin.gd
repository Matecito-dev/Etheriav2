@tool
extends EditorPlugin

const EXPORT_PLUGIN_SCRIPT := preload("res://addons/etheria_optimized_asset_export/export_plugin.gd")

var _asset_export_plugin: EditorExportPlugin


func _enter_tree() -> void:
	_asset_export_plugin = EXPORT_PLUGIN_SCRIPT.new()
	add_export_plugin(_asset_export_plugin)


func _exit_tree() -> void:
	if _asset_export_plugin != null:
		remove_export_plugin(_asset_export_plugin)
		_asset_export_plugin = null
