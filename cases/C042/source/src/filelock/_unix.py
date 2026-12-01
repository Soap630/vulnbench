        def _acquire_native(self) -> tuple[int, OSError, bool] | None:
            if (opened := self._open_lock_file()) is None:
                return None
            fd, created = opened
            self._mark_descriptor_pending(fd)
            # One guard covers the flock through the recording of the hold. A signal handler that raises in between
            # would otherwise leave an unreferenced descriptor, and its flock, open until the process exits.
            locked = False
            try:
                locked = _lock_fd_nonblocking(fd)
                if locked and self._finalize_locked_fd(fd):
                    return None
            except BaseException as exception:
                if not locked and isinstance(exception, OSError) and exception.errno == ENOSYS:
                    return fd, exception, created
                # Contention returns False from _lock_fd_nonblocking, so a raise here is a failure.
                self._mark_descriptor_released()
                os.close(fd)
                raise
            self._mark_descriptor_released()
            os.close(fd)  # contention or an unlinked inode; let the retry loop try again
            return None

        def _finalize_locked_fd(self, fd: int) -> bool:
            # Runs with the flock held; the caller closes fd on failure. A concurrent _release() may have unlinked
            # the file between our open() and flock(), which st_nlink 0 shows. That lock guards no name, so report
            # it and let the retry loop start over.
            if (stat_result := os.fstat(fd)).st_nlink == 0:
                return False
            os.ftruncate(fd, 0)
            self._apply_explicit_mode(fd)
            self._mark_descriptor_owned(fd, (stat_result.st_dev, stat_result.st_ino))
            return True

        def _apply_explicit_mode(self, fd: int) -> None:
            if self.has_explicit_mode:
                with suppress(PermissionError):
                    os.fchmod(fd, self._context.mode)
