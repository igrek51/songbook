import pytest

from crude.module.accounts.models import Account
from crude.module.proposals.models import SongProposal


@pytest.mark.django_db
def test_proposal_defaults_and_owner():
    account = Account.objects.create(id='2' * 32)
    proposal = SongProposal.objects.create(
        title='Proposed song',
        artist_name='Artist',
        content='[C G] lyrics',
        submitted_by=account,
    )

    assert proposal.status == 'proposed'
    assert proposal.source == 'app'
    assert proposal.submitted_by == account
    assert proposal.metadata == {}


@pytest.mark.django_db(transaction=True)
def test_deleting_account_deletes_proposals():
    account = Account.objects.create(id='3' * 32)
    SongProposal.objects.create(title='Proposed song', submitted_by=account)

    account.delete()

    assert SongProposal.objects.count() == 0
