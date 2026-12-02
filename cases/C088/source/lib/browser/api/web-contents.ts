  this.on('select-bluetooth-device', (event, devices, callback) => {
    if (this.listenerCount('select-bluetooth-device') === 0) {

      event.preventDefault();
      callback('');
    }
  });
