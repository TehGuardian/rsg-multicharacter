let selectedChar = null;
let nChar = 1;
let loadedCharacters = [];

const resourceName = (typeof GetParentResourceName === 'function')
  ? GetParentResourceName()
  : 'rsg-multicharacter';

function postNui(action, data = {}) {
  return $.post(`https://${resourceName}/${action}`, JSON.stringify(data));
}

function setLoadingText(text) {
  $('#loading-text').text(text);
}

function setActionState() {
  if (!selectedChar) {
    $('#play').hide();
    return;
  }

  const isEmpty = !selectedChar.data('cid');
  $('#play').show();
  $('#play-text').text(isEmpty ? 'Create a character' : 'Join the server');
  $('#delete').toggle(!isEmpty);
}

function setupCharInfo(cData) {
  return cData;
}

function renderSlots() {
  let html = '<div class="characters-grid">';
  for (let i = 1; i <= nChar; i++) {
    html += `<div class="character" id="char-${i}" data-cid="" data-citizenid="">
      <span id="slot-name">Slot #${i}</span>
      <span id="cid">Empty</span>
    </div>`;
  }
  html += '</div>';
  $('.characters-list').html(html);
}

function applyCharacters(characters) {
  loadedCharacters = characters || [];
  renderSlots();

  $.each(loadedCharacters, function(_, char) {
    const slot = $(`#char-${char.cid}`);
    if (!slot.length) return;
    slot.data('citizenid', char.citizenid);
    slot.data('cData', char);
    slot.data('cid', char.cid);
    slot.find('#slot-name').text(`${char.charinfo.firstname} ${char.charinfo.lastname}`);
    slot.find('#cid').text(char.citizenid);
  });

  const defaultSlot = $('#char-1');
  if (defaultSlot.length) {
    selectSlot(defaultSlot);
  }
}

function resetSelection() {
  if (selectedChar) selectedChar.removeClass('char-selected');
  selectedChar = null;
  setActionState();
}

function selectSlot(slot) {
  if (!slot || !slot.length) return;

  const cData = slot.data('cData');
  if (selectedChar) selectedChar.removeClass('char-selected');

  selectedChar = slot;
  selectedChar.addClass('char-selected');

  if (cData) {
    postNui('cDataPed', { cData: cData });
  } else {
    postNui('cDataPed', { cData: null });
  }

  setActionState();
}

$(document).on('click', '.character', function() {
  selectSlot($(this));
});

$('#play').on('click', function(e) {
  e.preventDefault();
  if (!selectedChar) return;

  const cid = selectedChar.data('cid');
  if (cid) {
    const cData = selectedChar.data('cData');
    postNui('selectCharacter', { cData: cData });
    return;
  }

  const slotId = Number(String(selectedChar.attr('id')).replace('char-', ''));
  if (!slotId || slotId < 1) return;
  postNui('createNewCharacter', { cid: slotId });
});

window.addEventListener('message', function(event) {
  const data = event.data || {};
  if (data.action === 'ui') {
    nChar = Number(data.nChar || 1);
    if (nChar < 1) nChar = 1;
    if (nChar > 5) nChar = 5;

    if (data.toggle) {
      $('.container').show();
      $('.welcomescreen').fadeIn(120);
      setLoadingText('Loading character data...');
      resetSelection();
      postNui('setupCharacters');
      setTimeout(function() {
        $('.welcomescreen').fadeOut(120);
        postNui('removeBlur');
      }, 700);
    } else {
      $('.container').hide();
      resetSelection();
    }
  }

  if (data.action === 'setupCharacters') {
    applyCharacters(data.characters || []);
  }

  if (data.action === 'setupCharInfo') {
    setupCharInfo(data.chardata);
  }
});
