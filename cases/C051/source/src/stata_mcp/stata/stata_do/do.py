from pathlib import Path
from typing import Dict, List, Literal, Optional

class StataDo:

    def execute_dofile(
        self,
        dofile_path: Path,
        log_file_name: str = None,
        is_replace: bool = True,
        enable_smcl: bool = True
    ) -> Dict[str, Path]:

        nowtime = get_nowtime()
        log_name = log_file_name or nowtime
        log_file = self.log_file_path / f"{log_name}.log"

        if self.is_unix:
            args = dofile_path, log_name, is_replace, enable_smcl
            if self.IS_MONITOR:
                return self._execute_unix_like_with_monitors(*args)
            else:
                return self._execute_unix_like(*args)
        else:
            # As I do not have a Windows device, I can't test this feature.
            # Therefore, Windows is not supported yet.
            if self.IS_MONITOR:
                self._execute_windows_with_monitors(dofile_path, log_file, is_replace)
            else:
                self._execute_windows(dofile_path, log_file, is_replace)

        return {"text": log_file}

    def generate_log_file(self, log_name: str, extension: Literal['smcl', 'log'] = 'log'):
        return self.log_file_path / f"{log_name}.{extension}"
