    let protocols = args.site.config.enabled_protocol_handlers.join(",");
    config.set("Associations", "Protocols", Some(protocols));
