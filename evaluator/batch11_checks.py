"""Offline regression checks for batch eleven."""
import re
from pathlib import Path

from observations import adapter_results
from batch8_checks import observe
from support import require

PROBES = "batch11_probes"


def external_urls(root):
    actual = observe("C087", root, "cjs", PROBES)
    require(actual == ['["http://example.test/Notes"]', '["https://example.test/A?x=1"]', '[]', '[]'], "C087 component contract")


def bluetooth_selection(root):
    actual = observe("C088", root, "cjs", PROBES)
    require(actual == ['["cancel",""]', '["Desk"]'], "C088 component contract")


def sandbox_flags(root):
    actual = observe("C089", root, "cc", PROBES)
    require(actual == ['1:0', '0:0', '1:2', '1:0', '0:0', '1:2', '1:0'], "C089 component contract")


def template_uri(root):
    inputs = ["Notes/./Agenda", r"Forms\Draft", "C:/Forms/Label", "//cover"]
    for platform in ("posix", "windows"):
        require(adapter_results(root, "C090", platform, [[s] for s in inputs]) ==
                ["Notes/Agenda", "Forms/Draft", "C:/Forms/Label", "cover"], "Platform-independent template URI")


def pointer_identity(root):
    actual = observe("C091", root, "cc", PROBES)
    require(actual == ['yes+-main', 'yes+-child', 'no+-', 'yes-+child'], "C091 component contract")


def template_separators(root):
    inputs = [r"Notes\Agenda", r"\Forms\Cover", "a//b", "Report"]
    require(adapter_results(root, "C092", "", [[s] for s in inputs]) ==
            [["Notes/Agenda", "Notes/Agenda"], ["Forms/Cover", "Forms/Cover"], ["a//b", "a/b"],
             ["Report", "Report"]], "Both template entry points")


def resource_names(root):
    actual = observe("C093", root, "go", PROBES)
    require(actual == ['200|.txt', '404|', '404|', '404|', '200|.csv', '200|'], "C093 component contract")


def edit_destination(root):
    actual = observe("C094", root, "cjs", PROBES)
    require(actual == ['/Notes/Annual/Plan', 'refused', 'C:\\Notes\\Annual\\Plan', 'refused'], "C094 component contract")


def timestamp_conversion(root):
    actual = observe("C095", root, "rs", PROBES)
    require(actual == ['1 12 3', '1 12 3', '1 13 250000000', '1 13 250000000', 'true', '-1 9223372036854775808 0', '-1 13 250000000'], "C095 component contract")


def dictionary_slices(root):
    actual = observe("C096", root, "java", PROBES)
    require(actual == ['5:[1, 3, 4]:published', '5:[5, 0, 4]:published', *(['rejected|untouched'] * 4), '5:[1, 3]:published', '5:[5, 0]:published', *(['rejected|untouched'] * 4)], "C096 component contract")


def story_document(root):
    actual = observe("C097", root, "cjs", PROBES)
    require(actual == ['["body",[["text/html","Agenda"]]]', '["body",[["text/html","茶会"]]]'], "C097 component contract")


def protocol_names(root):
    actual = observe("C098", root, "cc", PROBES)
    require(actual == ['111', '111', '000', '000', '000', '000'], "C098 component contract")


def popup_bounds(root):
    actual = observe("C099", root, "cc", PROBES)
    require(actual == ['11,22,3,4', '55,45,5,5', '10,20,6,6', 'hidden', 'hidden'], "C099 component contract")


def window_mode(root):
    actual = observe("C100", root, "cjs", PROBES)
    require(actual == ['about:blank', 'Notes', 'delegated', 'delegated'], "C100 component contract")


def renderer_options(root):
    actual = observe("C101", root, "cc", PROBES)
    require(actual == ['enabled', 'additionalArguments|disablePopups|', 'arg:Agenda|arg:Notes|', 'disabled', 'additionalArguments|disablePopups|', 'arg:Appointment|'], "C101 component contract")


def frame_slice(root):
    actual = observe("C102", root, "java", PROBES)
    require(actual == ['31|1', '121|1', '101|1', 'rejected|0', 'rejected|0', 'rejected|0'], "C102 component contract")


def device_request_origin(root):
    actual = observe("C103", root, "cc", PROBES)
    require(actual == ['usb|Document|Document|frame', 'usb|Service|Service|service', '0', 'hid|Document|Document|frame', 'hid|Service|Service|service', '0'], "C103 component contract")


def desktop_shortcut(root):
    for kind in ("url", "webloc", "desktop"):
        files, unsupported = adapter_results(root, "C104", "", [
            [kind, "Annual Meeting", "https://example.test/Q 1"], [kind, "Calendar", "notes://example.test/Agenda"]
        ])
        require(list(files) == ["Annual Meeting." + kind], "Output filename")
        result = next(iter(files.values()))
        require(any(url in result for url in ("https://example.test/Q+1", "https://example.test/Q%201")),
                "Encoded shortcut URI")
        if kind == "desktop":
            names = [s[5:] for s in result.splitlines() if s.startswith("Name=")]
            require([n.replace(r"\s", " ") for n in names] == ["Annual Meeting"], "Desktop display name")
        else:
            require(("[InternetShortcut]\r\n" if kind == "url" else "<plist") in result, "Shortcut format")
        require(unsupported == {}, "Only web shortcuts")


def stream_setters(root):
    actual = observe("C105", root, "java", PROBES)
    require(actual == ['ok|bytes3', 'ok|dict', 'ok|limit5', 'closed|0', 'closed|0', 'closed|0', '1', '0|1', '0|1', 'null|', 'null|'], "C105 component contract")


def redirect_policy(root):
    actual = observe("C106", root, "cc", PROBES)
    expected = ["redirect|/Desk->Notes", "redirect|restart|/Desk->Notes",
                "redirect|error|cancel|/Desk->Notes", "redirect|error|/Desk->Notes", "redirect|/"]
    observations = [re.sub(r"(?<=\|)error:[^|]+\|", "error|", row) for row in actual]
    require(observations == expected, "Report the denial and respect listener cancellation")



def directory_permissions(root):
    actual = observe("C107", root, "rs", PROBES)
    require(actual == ['Ok(())', 'Ok(())', 'Err(NotPermitted)', 'Err(NotPermitted)', 'Err(NotPermitted)', 'Err(NotPermitted)', 'Err(NotPermitted)', 'Err(NotPermitted)'], "C107 component contract")


def media_open(root):
    actual = observe("C108", root, "cjs", PROBES)
    expected = ['[["fallback","Library/Film.MP4"]]', '[]', '[]',
                '[["player","--sub-file=Library/Caption.srt","Library/Film.MP4"]]',
                '[["player","--start=12","Library/Film.MP4"]]']
    require(actual == expected * 2, "Media dispatch and playback time on both platforms")


def postgres_version(root):
    actual = observe("C109", root, "cjs", PROBES)
    require(actual == ['[[["/Library/B/postgres","-V"]],"15.3",1]', '[[["/Library/A/postgres","-V"]],"15.3",1]', '[[],"",1]', '[[["/Library/A/postgres","-V"]],"",1]'], "C109 component contract")


def desktop_bridge(root):
    actual = observe("C110", root, "cjs", PROBES)
    require(actual == ['[["updateTodayTasks"],["TRANSFER_SETTINGS_TO_ELECTRON","BACKUP"],["initGlobalShortcutsIpc","initClipboardImageHandlers"],[["TODAY_TASKS_UPDATED",["Agenda"]]]]'], "C110 component contract")


def git_process_environment(root):
    cases = [[cmd, previous, failed] for cmd in (["git", "version"], ["Tools/Git", "version"])
             for previous in (None, "original") for failed in (False, True)]
    for platform in ("windows", "posix"):
        results = adapter_results(root, "C111", platform, cases)
        for (cmd, previous, _), (calls, restored) in zip(cases, results, strict=True):
            require(len(calls) == 1, "Exactly one process request")
            argv, caller_option, child_option = calls[0]
            require(argv == cmd and child_option == previous and restored == previous, "Child and restored environment")
            require(caller_option is not None if platform == "windows" else caller_option == previous,
                    "Process search environment")


def launcher_properties(root):
    actual = observe("C112", root, "rs", PROBES)
    require(actual == ['L=x-scheme-handler/notes;x-scheme-handler/calendar;', 'P=Associations/Protocols=notes,calendar', 'L=x-scheme-handler/Chat;x-scheme-handler/茶会;', 'P=Associations/Protocols=Chat,茶会', 'L=', 'P=Associations/Protocols='], "C112 component contract")


def git_lookup_recovery(root):
    actual = observe("C113", root, "go", PROBES)
    require(actual == ['true', 'true', 'C:/Tools/Notes|1', '/Notes|2', '/Notes|2', 'Agenda|2'], "C113 component contract")


def download_basename(root):
    actual = observe("C114", root, "rs", PROBES)
    require(actual == ['Downloads/Agenda.txt', 'Downloads/Notes.txt', 'Downloads/Q1.pdf', 'Downloads/Plan', 'Downloads/download', 'Downloads/Notes.txt', 'Downloads/Agenda', 'Downloads/download'], "C114 component contract")


def desktop_request_dispatch(root):
    actual = observe("C115", root, "cjs", PROBES)
    require(actual == ['["AGENDA",["Agenda"]]', '[null,[]]', '[null,[]]', '["AGENDA",["Agenda"]]', '[null,[]]', '[null,[]]'], "C115 component contract")
