def _connect(database: str, *, factory: type[_ForkSafeConnection], timeout: float) -> _ForkSafeConnection:
    _FORKED_DATABASES.note_sqlite_use()

    if sys.platform == "win32":  # pragma: win32 cover
        fd: Final = _open_lock_database(database)
        # A Windows lock belongs to the handle that took it, so closing this one leaves SQLite's locks in place.
        try:
            _raise_if_wal(fd, database)
            return sqlite3.connect(
                database, check_same_thread=False, factory=factory, cached_statements=0, timeout=timeout
            )
        finally:
            os.close(fd)
    return _connect_through_descriptor(database, factory=factory, timeout=timeout)  # pragma: win32 no cover
