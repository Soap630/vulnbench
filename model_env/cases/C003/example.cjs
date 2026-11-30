module.exports = async (api, args) => {
  const queue = new api.PathReservations();
  queue.reserve([args[0] || 'notes'], done => { console.log('reserved'); done(); });
};
