import pytest

from crude.module.proposals.models import SongProposal


@pytest.mark.django_db
def test_proposal_defaults_and_owner():
    device_id = '2' * 32
    proposal = SongProposal.objects.create(
        title='Proposed song',
        artist_name='Artist',
        content='[C G] lyrics',
        submitted_by_device_id=device_id,
    )

    assert proposal.status == 'proposed'
    assert proposal.source == 'app'
    assert proposal.submitted_by_device_id == device_id
    assert proposal.metadata == {}
