  auto* requesting_frame = FrameForLockWidget(
      web_contents_, static_cast<content::WebContentsImpl*>(web_contents_)
                         ->mouse_lock_widget_for_testing());
  RequestPermission(requesting_frame, blink::PermissionType::POINTER_LOCK,
                    base::BindOnce(std::move(callback), web_contents_,
                                   user_gesture, last_unlocked_by_target),
                    user_gesture);
