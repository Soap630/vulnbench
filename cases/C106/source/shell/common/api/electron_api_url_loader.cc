  Emit("redirect", redirect_info, response_head.headers.get());

  if (!loader_)

    return;


  if (network::IsURLHandledByNetworkService(redirect_info.new_url) &&
      network::IsURLHandledByNetworkService(request_->url))
    return;
