  exec: (command: string) => _send('EXEC', command),

  updateTodayTasks: (tasks: any[]) => _send('TODAY_TASKS_UPDATED', tasks),
