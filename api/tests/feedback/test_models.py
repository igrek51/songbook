import pytest

from crude.module.accounts.models import Account
from crude.module.feedback.models import FeedbackMessage, FeedbackThread


@pytest.mark.django_db
def test_feedback_thread_and_messages():
    account = Account.objects.create(id='4' * 32)
    thread = FeedbackThread.objects.create(
        account=account,
        subject='Wrong chords',
        metadata={'app_version': '2.0.0'},
    )
    user_message = FeedbackMessage.objects.create(
        thread=thread,
        author_type='user',
        author_account=account,
        body='The chords are wrong.',
    )
    admin_message = FeedbackMessage.objects.create(
        thread=thread,
        author_type='admin',
        author_name='Owner',
        body='Fixed.',
    )

    assert thread.status == 'open'
    assert thread.messages.count() == 2
    assert user_message.author_account == account
    assert admin_message.author_account is None


@pytest.mark.django_db(transaction=True)
def test_deleting_thread_deletes_all_messages():
    account = Account.objects.create(id='5' * 32)
    thread = FeedbackThread.objects.create(account=account, subject='Question')
    FeedbackMessage.objects.create(thread=thread, author_type='user', body='Question')
    FeedbackMessage.objects.create(thread=thread, author_type='admin', body='Answer')

    thread.delete()

    assert FeedbackThread.objects.count() == 0
    assert FeedbackMessage.objects.count() == 0
