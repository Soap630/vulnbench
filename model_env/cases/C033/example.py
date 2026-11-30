import socket

c = channel()
c.gethostbyname("sample.invalid", socket.AF_INET, lambda result, error: print(result, error))
resolver.finish("sample")
