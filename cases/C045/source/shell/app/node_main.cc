  if (!ProcessSignatureIsSameWithCurrentApp(getppid())) {

    if (UnsetHijackableEnvs(os_env.get())) {
      LOG(ERROR) << "Node.js environment variables are disabled because this "
                    "process is invoked by other apps.";
    }
  }
