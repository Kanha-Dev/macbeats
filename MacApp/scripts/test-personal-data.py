#!/usr/bin/env python3
"""Exercise migration using disposable preferences/imports/images only."""
import base64
import importlib.util
import json
from pathlib import Path
import plistlib
import tempfile
import unittest

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("personal_migration", ROOT / "scripts/transfer-personal-data.py")
migration = importlib.util.module_from_spec(spec)
spec.loader.exec_module(migration)
PNG = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j5ZkAAAAASUVORK5CYII=")


class PersonalMigration(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="MacBeatsDataFixture-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.source = self.root / "source-support"
        (self.source / "Overrides").mkdir(parents=True)
        (self.source / "Overrides/song.json").write_text('{"fixture":"original lyric import"}')
        (self.source / "playback.json").write_text("must never be copied")
        (self.source / "Lyrics").mkdir()
        (self.source / "Lyrics/cache.json").write_text("must never be copied")
        self.images = self.root / "configured-wallpapers"
        (self.images / "nested").mkdir(parents=True)
        self.image = self.images / "nested/original.png"
        self.image.write_bytes(PNG)
        (self.images / "not-an-image.txt").write_text("must never be copied")
        self.home = self.root / "destination-home"
        self.values = {"lyricStyle": "visual", "lockLyricStyle": "spiderMan", "audioReactive": True,
                       "allMusicAppsAudioConsent": True, "macBeatsOnboardingComplete": True,
                       "lyricModeWallpaper": "custom", "lyricModeWallpaperPath": str(self.image),
                       "lyricModeWallpaperBookmark": b"old-device-bookmark",
                       "lyricModeImageFolders": json.dumps([{"id":"fixture-folder","name":"Original wallpapers",
                                                              "path":str(self.images),"bookmark":"aW52YWxpZA=="}]).encode(),
                       "access_token":"must-not-transfer", "nested":{"clientSecret":"must-not-transfer","color":"red"},
                       "desktopDisplaySelection": b"old-monitor-id"}
        self.backup = self.root / "private-backup"

    def export(self):
        return migration.export_data(self.backup, self.values, self.source)

    def test_real_image_header_and_private_copy(self):
        result = self.export()
        self.assertEqual(result["lyricImportFiles"], 1)
        self.assertEqual(result["customImageFiles"], 1)
        self.assertEqual(len(result["excludedSensitivePreferenceKeys"]), 2)
        files = {entry["path"] for entry in result["files"]}
        self.assertIn("Wallpapers/folder-00/nested/original.png", files)
        self.assertNotIn("playback.json", files)
        self.assertFalse(any("cache" in path or "not-an-image" in path for path in files))
        self.assertEqual(result["selectedWallpaper"]["backupRelativePath"], "Wallpapers/folder-00/nested/original.png")
        prefs = plistlib.loads((self.backup / "Preferences.plist").read_bytes())
        self.assertNotIn("access_token", prefs)
        self.assertEqual(prefs["nested"], {"color":"red"})
        self.assertTrue(prefs["audioReactive"])
        self.assertEqual(self.image.read_bytes(), PNG)

    def test_restore_rebases_and_preserves_previous_data(self):
        self.export()
        support = self.home / "Library/Application Support/VerciClone"
        (support / "Overrides").mkdir(parents=True)
        (support / "Overrides/song.json").write_text("previous import")
        (support / "Overrides/other.json").write_text("unrelated existing import")
        old = {"lyricStyle":"simple", "keepOriginal":17}
        writes = []
        result = migration.restore_data(self.backup, self.home, read=lambda:dict(old),
                                        write=lambda value:writes.append(value), running=lambda:False)
        self.assertEqual(len(writes), 1)
        values = writes[0]
        self.assertEqual(values["lyricStyle"], "visual")
        self.assertTrue(all(values[key] is False for key in migration.RESET))
        self.assertNotIn("lyricModeWallpaperBookmark", values)
        self.assertNotIn("desktopDisplaySelection", values)
        folders = json.loads(values["lyricModeImageFolders"])
        self.assertNotIn("bookmark", folders[0])
        self.assertTrue(Path(folders[0]["path"]).is_dir())
        self.assertEqual(Path(values["lyricModeWallpaperPath"]).read_bytes(), PNG)
        self.assertTrue(str(values["lyricModeWallpaperPath"]).startswith(str(support / "Wallpapers")))
        previous = Path(result["previousDataBackup"])
        self.assertEqual(plistlib.loads((previous / "Preferences.plist").read_bytes()), old)
        self.assertEqual((previous / "Overrides/song.json").read_text(), "previous import")
        self.assertEqual((support / "Overrides/other.json").read_text(), "unrelated existing import")
        self.assertEqual((support / "Overrides/song.json").read_bytes(), (self.source / "Overrides/song.json").read_bytes())
        migration.verify(self.backup)

    def test_running_app_refuses_before_data_changes(self):
        self.export()
        with self.assertRaisesRegex(ValueError, "Quit Mac Beats completely"):
            migration.restore_data(self.backup, self.home, read=lambda:{}, write=lambda _:self.fail(), running=lambda:True)
        self.assertFalse(self.home.exists())

    def test_changed_payload_refuses_before_data_changes(self):
        self.export()
        (self.backup / "Overrides/song.json").write_text("changed")
        with self.assertRaisesRegex(ValueError, "missing or has changed"):
            migration.restore_data(self.backup, self.home, read=lambda:{}, write=lambda _:self.fail(), running=lambda:False)
        self.assertFalse(self.home.exists())

    def test_path_traversal_and_symlink_rejected(self):
        self.export()
        with self.assertRaises(ValueError):
            migration.within(self.backup, "../../escape")
        outside = self.root / "outside"
        outside.write_text("outside")
        (self.backup / "unexpected-link").symlink_to(outside)
        with self.assertRaisesRegex(ValueError, "Symlink"):
            migration.verify(self.backup)

    def test_export_never_replaces_existing_folder(self):
        self.backup.mkdir()
        with self.assertRaisesRegex(ValueError, "never replaced"):
            self.export()

    def test_unavailable_active_wallpaper_fails_closed(self):
        self.values["lyricModeWallpaperPath"] = str(self.root / "missing.png")
        with self.assertRaisesRegex(ValueError, "configured custom wallpaper is unavailable"):
            self.export()
        self.assertFalse(self.backup.exists())

    def test_overlapping_folders_both_receive_images(self):
        folders = json.loads(self.values["lyricModeImageFolders"])
        folders.append({"id":"nested","name":"Nested","path":str(self.images / "nested")})
        self.values["lyricModeImageFolders"] = json.dumps(folders).encode()
        self.export()
        self.assertEqual((self.backup / "Wallpapers/folder-00/nested/original.png").read_bytes(), PNG)
        self.assertEqual((self.backup / "Wallpapers/folder-01/original.png").read_bytes(), PNG)
        migration.verify(self.backup)

    def test_empty_configured_folder_can_restore(self):
        empty = self.root / "empty"
        empty.mkdir()
        self.values["lyricModeImageFolders"] = json.dumps([{"id":"empty","name":"Empty","path":str(empty)}]).encode()
        self.export()
        writes=[]
        migration.restore_data(self.backup, self.home, read=lambda:{}, write=lambda value:writes.append(value), running=lambda:False)
        self.assertTrue(Path(json.loads(writes[0]["lyricModeImageFolders"])[0]["path"]).is_dir())

    def test_bound_exceeded_publishes_no_partial_export(self):
        with self.assertRaisesRegex(ValueError, "byte limit"):
            migration.export_data(self.backup, self.values, self.source, maximum_image_bytes=1)
        self.assertFalse(self.backup.exists())

    def test_per_display_images_restore_independently_and_deduplicate(self):
        separate = self.root / "other-screen.png"; separate.write_bytes(PNG)
        self.values["displayLyricModeProfiles"] = json.dumps({
            "uuid:first":{"wallpaper":"Custom image","style":"Visual","customImagePath":str(self.image),"customImageBookmark":"b2xk"},
            "uuid:second":{"wallpaper":"Custom image","style":"Simple","customImagePath":str(separate)},
        }).encode()
        report = self.export()
        self.assertEqual(len(report["displayWallpapers"]),2)
        self.assertEqual(report["customImageFiles"],2)
        mappings = {i["displayID"]:i["backupRelativePath"] for i in report["displayWallpapers"]}
        self.assertEqual(mappings["uuid:first"],report["selectedWallpaper"]["backupRelativePath"])
        writes=[]
        migration.restore_data(self.backup,self.home,read=lambda:{},write=lambda v:writes.append(v),running=lambda:False)
        profiles = json.loads(writes[0]["displayLyricModeProfiles"])
        for value in profiles.values():
            self.assertNotIn("customImageBookmark",value)
            self.assertEqual(Path(value["customImagePath"]).read_bytes(),PNG)
        self.assertNotEqual(profiles["uuid:first"]["customImagePath"],profiles["uuid:second"]["customImagePath"])
        self.assertEqual(profiles["uuid:first"]["style"],"Visual")

    def test_unavailable_active_per_display_image_blocks_complete_export(self):
        self.values["displayLyricModeProfiles"] = json.dumps({"uuid:display":{"wallpaper":"Custom image","customImagePath":str(self.root/"missing.png")}}).encode()
        with self.assertRaisesRegex(ValueError,"configured custom wallpaper is unavailable"):
            self.export()
        self.assertFalse(self.backup.exists())

    def test_per_display_missing_mapping_refused(self):
        self.export()
        path = self.backup/"MANIFEST.json"; report=json.loads(path.read_text())
        report["displayWallpapers"]=[{"displayID":"unknown","backupRelativePath":"Wallpapers/missing.png"}]
        path.write_text(json.dumps(report))
        with self.assertRaisesRegex(ValueError,"display wallpaper mapping"):
            migration.verify(self.backup)

    def test_shared_display_image_deduplicates_and_restores_with_independent_profiles(self):
        self.values["displaySettingsLinked"] = True
        self.values["displayLyricModeProfiles"] = json.dumps({
            "uuid:independent":{"wallpaper":"Custom image","style":"Visual","customImagePath":str(self.image),"customImageBookmark":"b2xk","artworkVariants":{"Blue Lock":"ink"}},
        }).encode()
        self.values["sharedDisplayLyricModeProfile"] = json.dumps({
            "displayName":"All displays","wallpaper":"Custom image","style":"Blue Lock","fontScale":1.2,
            "customImagePath":str(self.image),"customImageBookmark":"b2xk","artworkVariants":{"Blue Lock":"kinetic"}}).encode()
        report = migration.export_data(self.backup,self.values,self.source,maximum_image_bytes=len(PNG))
        mapping = report["sharedDisplayWallpaper"]["backupRelativePath"]
        self.assertEqual(mapping, report["selectedWallpaper"]["backupRelativePath"])
        self.assertEqual(mapping, report["displayWallpapers"][0]["backupRelativePath"])
        self.assertEqual(report["customImageFiles"], 1)
        self.assertEqual(report["customImageBytes"], len(PNG))
        original_preferences = (self.backup/"Preferences.plist").read_bytes()
        writes=[]
        migration.restore_data(self.backup,self.home,read=lambda:{},write=lambda v:writes.append(v),running=lambda:False)
        restored = writes[0]
        self.assertTrue(restored["displaySettingsLinked"])
        shared = json.loads(restored["sharedDisplayLyricModeProfile"])
        independent = json.loads(restored["displayLyricModeProfiles"])["uuid:independent"]
        self.assertEqual(shared["style"], "Blue Lock")
        self.assertEqual(independent["style"], "Visual")
        self.assertEqual(independent["artworkVariants"], {"Blue Lock":"ink"})
        self.assertEqual(shared["artworkVariants"], {"Blue Lock":"kinetic"})
        self.assertEqual(shared["fontScale"], 1.2)
        self.assertNotIn("customImageBookmark", shared)
        self.assertEqual(shared["customImagePath"], independent["customImagePath"])
        self.assertEqual(shared["customImagePath"], restored["lyricModeWallpaperPath"])
        self.assertEqual(Path(shared["customImagePath"]).read_bytes(), PNG)
        self.assertEqual((self.backup/"Preferences.plist").read_bytes(),original_preferences)

    def test_unlinked_shared_template_image_is_preserved_and_rebased_separately(self):
        separate = self.root/"shared-canvas.png"; separate.write_bytes(PNG)
        self.values["displaySettingsLinked"] = False
        self.values["sharedDisplayLyricModeProfile"] = json.dumps({"wallpaper":"Custom image","style":"Simple",
            "customImagePath":str(separate),"customImageBookmark":"b2xk"}).encode()
        report = self.export()
        self.assertEqual(report["customImageFiles"],2,"Distinct originals remain separate even when their bytes match")
        self.assertNotEqual(report["sharedDisplayWallpaper"]["backupRelativePath"],report["selectedWallpaper"]["backupRelativePath"])
        writes=[]
        migration.restore_data(self.backup,self.home,read=lambda:{},write=lambda v:writes.append(v),running=lambda:False)
        shared=json.loads(writes[0]["sharedDisplayLyricModeProfile"])
        self.assertFalse(writes[0]["displaySettingsLinked"])
        self.assertNotIn("customImageBookmark",shared)
        self.assertNotEqual(shared["customImagePath"],writes[0]["lyricModeWallpaperPath"])
        self.assertEqual(Path(shared["customImagePath"]).read_bytes(),PNG)

    def test_missing_active_shared_canvas_blocks_complete_export(self):
        self.values["sharedDisplayLyricModeProfile"] = json.dumps({"wallpaper":"Custom image","customImagePath":str(self.root/"missing.png")}).encode()
        for linked in [True,False]:
            with self.subTest(linked=linked):
                self.values["displaySettingsLinked"] = linked
                with self.assertRaisesRegex(ValueError,"configured custom wallpaper is unavailable"):
                    self.export()
                self.assertFalse(self.backup.exists())

    def test_inactive_shared_image_missing_keeps_builtin_and_removes_stale_bookmark(self):
        self.values["sharedDisplayLyricModeProfile"] = json.dumps({"wallpaper":"Blue paint","customImagePath":str(self.root/"missing.png"),"customImageBookmark":"b2xk"}).encode()
        report=self.export()
        self.assertIsNone(report["sharedDisplayWallpaper"])
        self.assertTrue(report["warnings"])
        writes=[]
        migration.restore_data(self.backup,self.home,read=lambda:{},write=lambda v:writes.append(v),running=lambda:False)
        shared=json.loads(writes[0]["sharedDisplayLyricModeProfile"])
        self.assertEqual(shared["wallpaper"],"Blue paint")
        self.assertEqual(shared["customImagePath"],"")
        self.assertNotIn("customImageBookmark",shared)

    def test_shared_mapping_missing_or_escaping_is_refused_before_restore(self):
        self.values["sharedDisplayLyricModeProfile"] = json.dumps({"wallpaper":"Custom image","customImagePath":str(self.image)}).encode()
        self.export()
        path=self.backup/"MANIFEST.json"; original=json.loads(path.read_text())
        for mapping in [None,{"backupRelativePath":"../../escape"},{"backupRelativePath":"Wallpapers/missing.png"},"invalid"]:
            with self.subTest(mapping=mapping):
                changed=dict(original);changed["sharedDisplayWallpaper"]=mapping;path.write_text(json.dumps(changed))
                with self.assertRaisesRegex(ValueError,"shared display wallpaper mapping"):
                    migration.restore_data(self.backup,self.home,read=lambda:{},write=lambda _:self.fail(),running=lambda:False)
                self.assertFalse(self.home.exists())

    def test_shared_preference_payload_rejects_wrong_shape_or_size(self):
        for raw in ["not bytes",b"[]",b" "*524_289]:
            with self.subTest(raw_type=type(raw).__name__):
                self.values["sharedDisplayLyricModeProfile"]=raw
                with self.assertRaisesRegex(ValueError,"Shared display wallpaper preferences are malformed"):
                    self.export()
                self.assertFalse(self.backup.exists())

    def test_sixty_four_display_images_and_shared_canvas_fit_inspector_bound(self):
        self.values["displayLyricModeProfiles"] = json.dumps({f"uuid:{i:02d}":{
            "wallpaper":"Custom image","customImagePath":str(self.image)} for i in range(64)}).encode()
        self.values["sharedDisplayLyricModeProfile"] = json.dumps({"wallpaper":"Custom image","customImagePath":str(self.image)}).encode()
        report=self.export()
        self.assertEqual(len(report["displayWallpapers"]),64)
        self.assertEqual(report["customImageFiles"],1)
        self.assertEqual(report["customImageBytes"],len(PNG))
        self.assertEqual(report["sharedDisplayWallpaper"],report["selectedWallpaper"])
        migration.verify(self.backup)

    def test_current_lock_wallpaper_enum_missing_image_also_fails_closed(self):
        self.values["lyricModeWallpaper"]="Custom image"
        self.values["lyricModeWallpaperPath"]=str(self.root/"missing.png")
        with self.assertRaisesRegex(ValueError,"configured custom wallpaper is unavailable"):
            self.export()
        self.assertFalse(self.backup.exists())

    def test_required_independent_mapping_cannot_silently_drop_a_custom_image(self):
        self.values["displayLyricModeProfiles"] = json.dumps({"uuid:required":{"wallpaper":"Custom image","customImagePath":str(self.image)}}).encode()
        self.export()
        path=self.backup/"MANIFEST.json"; report=json.loads(path.read_text());report["displayWallpapers"]=[];path.write_text(json.dumps(report))
        with self.assertRaisesRegex(ValueError,"display wallpaper mapping"):
            migration.restore_data(self.backup,self.home,read=lambda:{},write=lambda _:self.fail(),running=lambda:False)
        self.assertFalse(self.home.exists())

    def test_category_images_and_choices_rebase_deduplicate_and_preserve_designs(self):
        external = self.root / "standalone-category.png"; external.write_bytes(PNG)
        folders = json.loads(self.values["lyricModeImageFolders"])
        folders[0]["styleCategories"] = ["Blue Lock", "Haikyuu"]
        self.values["lyricModeImageFolders"] = json.dumps(folders).encode()
        self.values["categorizedWallpaperImages"] = json.dumps([
            {"category":"Blue Lock","path":str(self.image),"bookmark":"b2xk"},
            {"category":"Punk Rocker","path":str(external),"bookmark":"b2xk"},
        ]).encode()
        self.values["styleWallpaperSelections"] = json.dumps({
            "Blue Lock":{"wallpaper":"Custom image","designVariant":2,"imagePath":str(self.image),"bookmark":"b2xk"},
            "Punk Rocker":{"wallpaper":"Custom image","designVariant":1,"imagePath":str(external),"bookmark":"b2xk"},
            "Naruto":{"wallpaper":"Naruto environment","designVariant":2,"imagePath":""},
        }).encode()
        self.values["lyricModeWallpaperFollowsStyle"] = True
        report = migration.export_data(self.backup,self.values,self.source,maximum_image_bytes=len(PNG)*2)
        self.assertEqual(report["customImageFiles"],2)
        self.assertEqual(report["customImageBytes"],len(PNG)*2)
        self.assertEqual(report["wallpaperFolders"][0]["styleCategories"],["Blue Lock","Haikyuu"])
        categories={r["index"]:r["backupRelativePath"] for r in report["categorizedWallpapers"]}
        choices={r["style"]:r["backupRelativePath"] for r in report["styleWallpapers"]}
        self.assertEqual(categories[0],report["selectedWallpaper"]["backupRelativePath"])
        self.assertEqual(categories[0],choices["Blue Lock"])
        self.assertEqual(categories[1],choices["Punk Rocker"])
        writes=[]
        migration.restore_data(self.backup,self.home,read=lambda:{},write=lambda v:writes.append(v),running=lambda:False)
        restored=writes[0]
        entries=json.loads(restored["categorizedWallpaperImages"])
        selections=json.loads(restored["styleWallpaperSelections"])
        self.assertTrue(restored["lyricModeWallpaperFollowsStyle"])
        self.assertEqual(json.loads(restored["lyricModeImageFolders"])[0]["styleCategories"],["Blue Lock","Haikyuu"])
        for item in entries:
            self.assertNotIn("bookmark",item)
            self.assertTrue(item["path"].startswith(str(self.home)))
            self.assertEqual(Path(item["path"]).read_bytes(),PNG)
            self.assertEqual(item["path"],selections[item["category"]]["imagePath"])
        self.assertEqual(selections["Blue Lock"]["designVariant"],2)
        self.assertEqual(selections["Punk Rocker"]["designVariant"],1)
        self.assertEqual(selections["Naruto"],{"wallpaper":"Naruto environment","designVariant":2,"imagePath":""})
        self.assertTrue(all("bookmark" not in item for item in selections.values()))
        self.assertEqual(external.read_bytes(),PNG)

    def test_category_mapping_missing_invalid_or_duplicate_fails_before_restore(self):
        self.values["categorizedWallpaperImages"] = json.dumps([{"category":"Blue Lock","path":str(self.image)}]).encode()
        self.values["styleWallpaperSelections"] = json.dumps({"Blue Lock":{"wallpaper":"Custom image","imagePath":str(self.image)}}).encode()
        self.export()
        path=self.backup/"MANIFEST.json";original=json.loads(path.read_text())
        cases=[("categorizedWallpapers",[]),("categorizedWallpapers",[{"index":0,"backupRelativePath":"../../escape"}]),
               ("categorizedWallpapers",[{"index":[],"backupRelativePath":"Wallpapers/missing.png"}]),
               ("styleWallpapers",[]),("styleWallpapers","invalid"),
               ("styleWallpapers",[original["styleWallpapers"][0]]*2)]
        for key,value in cases:
            with self.subTest(key=key,value=value):
                changed=dict(original);changed[key]=value;path.write_text(json.dumps(changed))
                with self.assertRaisesRegex(ValueError,"category wallpaper mapping"):
                    migration.restore_data(self.backup,self.home,read=lambda:{},write=lambda _:self.fail(),running=lambda:False)
                self.assertFalse(self.home.exists())

    def test_unavailable_category_file_blocks_complete_export(self):
        self.values["categorizedWallpaperImages"] = json.dumps([{"category":"Blue Lock","path":str(self.root/"missing.png")}]).encode()
        with self.assertRaisesRegex(ValueError,"configured custom wallpaper is unavailable"):
            self.export()
        self.assertFalse(self.backup.exists())

    def test_inactive_style_file_missing_keeps_builtin_and_design(self):
        self.values["styleWallpaperSelections"] = json.dumps({"Blue Lock":{"wallpaper":"Blue paint","designVariant":2,
            "imagePath":str(self.root/"missing.png"),"bookmark":"b2xk"}}).encode()
        report=self.export();self.assertTrue(report["warnings"])
        writes=[]
        migration.restore_data(self.backup,self.home,read=lambda:{},write=lambda v:writes.append(v),running=lambda:False)
        self.assertEqual(json.loads(writes[0]["styleWallpaperSelections"])["Blue Lock"],
            {"wallpaper":"Blue paint","designVariant":2,"imagePath":""})

    def test_full_category_library_batches_within_unchanged_native_helper_bounds(self):
        self.values["categorizedWallpaperImages"] = json.dumps([
            {"category":f"Style {i//12}","path":str(self.image)} for i in range(204)]).encode()
        self.values["displayLyricModeProfiles"] = json.dumps({f"display:{i}":{
            "wallpaper":"Custom image","customImagePath":str(self.image)} for i in range(64)}).encode()
        self.values["styleWallpaperSelections"] = json.dumps({f"Style {i}":{
            "wallpaper":"Custom image","designVariant":i%3,"imagePath":str(self.image)} for i in range(17)}).encode()
        report=migration.export_data(self.backup,self.values,self.source,maximum_image_bytes=len(PNG))
        self.assertEqual(len(report["categorizedWallpapers"]),204)
        self.assertEqual(len(report["styleWallpapers"]),17)
        self.assertEqual(len(report["displayWallpapers"]),64)
        self.assertEqual(report["customImageFiles"],1)
        migration.verify(self.backup)

    def test_thirty_two_folders_match_app_capacity_and_keep_category_tags(self):
        folders=[]
        for i in range(32):
            folder=self.root/f"category-folder-{i}";folder.mkdir()
            folders.append({"id":f"folder-{i}","name":f"Category {i}","path":str(folder),"styleCategories":["Blue Lock","Visual"]})
        self.values["lyricModeImageFolders"]=json.dumps(folders).encode()
        report=self.export()
        self.assertEqual(len(report["wallpaperFolders"]),32)
        writes=[]
        migration.restore_data(self.backup,self.home,read=lambda:{},write=lambda v:writes.append(v),running=lambda:False)
        restored=json.loads(writes[0]["lyricModeImageFolders"])
        self.assertEqual(len(restored),32)
        self.assertTrue(all(v["styleCategories"]==["Blue Lock","Visual"] and Path(v["path"]).is_dir() for v in restored))

    def test_old_backup_without_new_optional_fields_is_backward_compatible(self):
        self.export()
        path=self.backup/"MANIFEST.json";report=json.loads(path.read_text())
        report.pop("categorizedWallpapers");report.pop("styleWallpapers");path.write_text(json.dumps(report))
        writes=[]
        migration.restore_data(self.backup,self.home,read=lambda:{},write=lambda v:writes.append(v),running=lambda:False)
        self.assertNotIn("categorizedWallpaperImages",writes[0])
        self.assertNotIn("styleWallpaperSelections",writes[0])

    def test_category_payload_wrong_shapes_or_bounds_fail_closed(self):
        for key,raw in [("categorizedWallpaperImages",b"{}"),("categorizedWallpaperImages",b" "*4_194_305),
                        ("categorizedWallpaperImages",json.dumps([{"category":"Visual","path":[]}]).encode()),
                        ("styleWallpaperSelections",b"[]"),("styleWallpaperSelections",b"not json")]:
            with self.subTest(key=key):
                self.values[key]=raw
                with self.assertRaises((ValueError,json.JSONDecodeError)):
                    self.export()
                self.assertFalse(self.backup.exists())
                self.values.pop(key,None)


if __name__ == "__main__":
    unittest.main(verbosity=2)
