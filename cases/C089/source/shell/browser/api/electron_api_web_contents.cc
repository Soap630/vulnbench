    if (initiator && initiator->GetParent()) {

      const SandboxFlags flags = initiator->active_sandbox_flags();
      auto allow = [flags](SandboxFlags flag) {
        return (flags & flag) == SandboxFlags::kNone;
      };
      if (!allow(SandboxFlags::kPopups)) {
        initiator->AddMessageToConsole(
            blink::mojom::ConsoleMessageLevel::kError,
            "Blocked opening a new window because the iframe is sandboxed "
            "and the 'allow-popups' keyword is not set.");
        return nullptr;
      }

      if (!allow(SandboxFlags::kPropagatesToAuxiliaryBrowsingContexts)) {
        inherited_sandbox_flags = flags;
      }
    }
