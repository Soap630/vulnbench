lock = Lock(created=True, mode=0o600)
lock._acquire_native()
print(lock.owned, oct(file.mode))
